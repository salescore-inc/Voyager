#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin="${ACTOR_SYSTEM_BIN:?Set ACTOR_SYSTEM_BIN to the 0.3.0 build directory containing actor-system and ActorSystemDistributed.swiftmodule}"
sources=Sources/VoyagerActors
output=$(mktemp -d)
trap 'rm -rf "$output"' EXIT
args=()
for file in "$sources"/{Messages,Service}/*.swift; do
    args+=(--source "$PWD/$file")
done
"$bin/actor-system" generate --module VoyagerActors --package voyager --profile nativeHost \
    --source-root "$PWD/$sources" "${args[@]}" --lock "$PWD/ActorSchema.lock" \
    --output "$output" --swiftc "$(xcrun --find swiftc)" \
    --compiler-arg -package-name --compiler-arg voyager --compiler-arg -sdk --compiler-arg "$(xcrun --sdk macosx --show-sdk-path)" \
    --compiler-arg -I --compiler-arg "$bin"

# Only the Swift projections are portable. The generator manifest includes the absolute input path.
mkdir -p "$sources/Generated/Native"
for file in ActorSchema.generated.swift ActorCodecs.generated.swift Native/ActorRegistrations.generated.swift; do
    install -m 644 "$output/$file" "$sources/Generated/$file"
done

# The connection installs the bootstrap explicitly. Do not also register it via the actor.
python3 - "$sources/Generated" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
native = root / 'Native/ActorRegistrations.generated.swift'
schema = root / 'ActorSchema.generated.swift'
registration, marker, provider = native.read_text().partition('extension Service: SwiftActorSystemBootstrapProvider {')
if not marker or provider.strip() != 'public nonisolated static var actorSystemBootstrap: any SwiftActorSystemBootstrap.Type { VoyagerActorsActorSystemBootstrap.self }\n}':
    raise SystemExit('Review the new automatic bootstrap projection before regenerating.')
native.write_text(registration.rstrip().replace('VoyagerActorsActorSystemBootstrap', 'Registration')
                  .replace('VoyagerActorsActorSchemaModule', 'Schema') + '\n')
schema.write_text(schema.read_text().replace('VoyagerActorsActorSchemaModule', 'Schema'))
PY
