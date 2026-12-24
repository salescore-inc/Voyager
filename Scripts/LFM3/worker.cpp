// Private, single-flight JSONL adapter for the pinned llama.cpp server context.
// No HTTP routes, model downloads, tools, or local file references in messages.
#include "server-context.h"
#include "arg.h"
#include <iostream>
#include <thread>

static void emit(json frame) {
    std::cout << frame.dump() << std::endl;
}

static void generate(server_context & engine, const server_context_meta & meta, const llama_vocab * vocab,
                     const common_params & params, json & request) {
    const auto id = request.at("id").get<int64_t>();
    auto reader = engine.get_response_reader();
    server_task task(SERVER_TASK_TYPE_COMPLETION);
    task.id = reader.get_new_id();
    task.cli = true;
    task.params.stream = true;
    task.params.cache_prompt = false;
    task.params.n_predict = request.at("limit").get<int>();
    task.params.speculative = params.speculative;
    task.params.sampling = params.sampling;
    common_chat_session session;
    try {
        json body = {{"messages", request.at("messages")}, {"stream", true}};
        oaicompat_chat_params_parse(vocab, body, meta.chat_params, task.cli_files, session);
        task.cli_prompt = session.prompt().str();
        if (!task.cli_files.empty()) {
            // CLI tokenization uses the engine marker, while each template owns a fresh marker.
            const auto & marker = session.media_marker();
            const auto pos = task.cli_prompt.find(marker);
            if (marker.empty() || pos == std::string::npos || task.cli_files.size() != 1) {
                throw std::invalid_argument("missing image");
            }
            task.cli_prompt.replace(pos, marker.size(), get_media_marker());
        }
        task.apply_chat_session(session);
    } catch (const std::invalid_argument &) {
        emit({{"id", id}, {"event", "invalid"}});
        return;
    }
    std::vector<server_task> tasks;
    tasks.push_back(std::move(task));
    reader.post_tasks(std::move(tasks), session);
    const auto send = [id](const auto & deltas) {
        for (const auto & part : deltas) {
            if (!part.content_delta.empty()) {
                emit({{"id", id}, {"event", "text"}, {"text", part.content_delta}});
            }
        }
    };
    while (reader.has_next()) {
        auto result = reader.next([] { return false; });
        if (auto * error = dynamic_cast<server_task_result_error *>(result.get())) {
            if (error->err_type != ERROR_TYPE_INVALID_REQUEST && error->err_type != ERROR_TYPE_EXCEED_CONTEXT_SIZE) {
                throw std::runtime_error("inference failed");
            }
            emit({{"id", id}, {"event", "invalid"}});
            return;
        }
        if (auto * part = dynamic_cast<server_task_result_cmpl_partial *>(result.get())) {
            send(part->oaicompat_msg_diffs);
            continue;
        }
        auto & final = dynamic_cast<server_task_result_cmpl_final &>(*result);
        send(final.oaicompat_msg_diffs);
        const bool limit = final.stop == STOP_TYPE_LIMIT_TOKEN || final.stop == STOP_TYPE_LIMIT_CONTEXT;
        if (!limit && final.stop != STOP_TYPE_EOS && final.stop != STOP_TYPE_WORD) {
            throw std::runtime_error("unexpected terminal");
        }
        emit({{"id", id}, {"event", limit ? "limit" : "stop"}, {"generated", final.n_decoded},
              {"cached", final.n_prompt_tokens_cache}, {"proposed", final.stats.n_draft_tokens},
              {"accepted", final.stats.n_draft_accepted}});
        return;
    }
    throw std::runtime_error("no terminal");
}

static int run(int argc, char ** argv) {
    common_init();
    common_params params;
    if (!common_params_parse(argc, argv, params, LLAMA_EXAMPLE_SERVER)) return 1;
    llama_backend_init();
    const auto gpu = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU);
    if (!gpu || std::string(ggml_backend_reg_name(ggml_backend_dev_backend_reg(gpu))) != "MTL") return 2;
    params.n_parallel = 1;
    params.n_ctx = 8192;
    params.n_gpu_layers = 99;
    params.fit_params = false;
    params.speculative.types = {COMMON_SPECULATIVE_TYPE_DRAFT_DFLASH2};
    params.speculative.draft.n_max = 15;
    params.speculative.draft.n_gpu_layers = 99;
    params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED;
    params.enable_reasoning = 0;
    params.sampling.temp = 0;
    params.ctx_shift = false;
    params.cache_ram_mib = 0;
    params.cache_prompt = false;
    server_context engine;
    if (params.mmproj.path.empty() || !engine.load_model(params)) return 3;
    auto meta = engine.get_meta();
    if (!meta.has_inp_image) return 4;
    const auto vocab = llama_model_get_vocab(llama_get_model(engine.get_llama_context()));
    // The engine owns the model and vocabulary until the decode loop has joined.
    std::thread loop([&] { engine.start_loop(); });
    int status = 0;
    try {
        std::string line;
        while (std::getline(std::cin, line)) {
            auto request = json::parse(line);
            generate(engine, meta, vocab, params, request);
        }
    } catch (...) {
        status = 5;
    }
    engine.terminate();
    loop.join();
    return status;
}

int main(int argc, char ** argv) {
    @autoreleasepool {
        return run(argc, argv);
    }
}
