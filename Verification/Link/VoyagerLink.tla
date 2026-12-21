--------------------------- MODULE VoyagerLink ---------------------------
EXTENDS Naturals, FiniteSets
VARIABLES epoch, pending, delivered, failed, live
vars == <<epoch,pending,delivered,failed,live>>
Calls == {1,2}
Init == epoch = 1 /\ pending = {} /\ delivered = {} /\ failed = {} /\ live = TRUE
Send(c) ==
    /\ live /\ c \notin pending \cup delivered \cup failed
    /\ pending' = pending \cup {c}
    /\ UNCHANGED <<epoch,delivered,failed,live>>
Reply(c,e) ==
    /\ live /\ e = epoch /\ c \in pending
    /\ pending' = pending \ {c} /\ delivered' = delivered \cup {c}
    /\ UNCHANGED <<epoch,failed,live>>
Cancel(c) ==
    /\ c \in pending /\ failed' = failed \cup {c} /\ pending' = pending \ {c}
    /\ UNCHANGED <<epoch,delivered,live>>
Disconnect ==
    /\ live /\ live' = FALSE /\ failed' = failed \cup pending /\ pending' = {}
    /\ UNCHANGED <<epoch,delivered>>
Reconnect ==
    /\ ~live /\ epoch = 1 /\ epoch' = 2 /\ live' = TRUE
    /\ pending' = {} /\ delivered' = {} /\ failed' = {}
Next ==
    \/ \E c \in Calls: Send(c) \/ Cancel(c) \/ (\E e \in 1..epoch: Reply(c,e))
    \/ Disconnect \/ Reconnect \/ (~live /\ epoch = 2 /\ UNCHANGED vars)
Safe ==
    /\ pending \cap (delivered \cup failed) = {}
    /\ delivered \cap failed = {}
    /\ (~live => pending = {})
Fresh == [][\A c \in Calls, e \in 1..epoch: Reply(c,e) => epoch = e]_vars
NoReplay == [][(epoch # epoch' => pending' = {}) /\ (epoch = epoch' =>
    (delivered \subseteq delivered' /\ failed \subseteq failed' /\ pending \subseteq pending' \cup delivered' \cup failed'))]_vars
=========================================================================
