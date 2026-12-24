---- MODULE VoyagerCache ----
EXTENDS Naturals
VARIABLES lease, scope, current, requested, reuse
vars == <<lease, scope, current, requested, reuse>>
Leases == {1,2}
Scopes == {"prefix","conversationA","conversationB","toolsChanged","image"}
Init == /\ lease = 0 /\ scope = "none" /\ current = 0 /\ requested = "none" /\ reuse = FALSE
Start == /\ current = 0
         /\ current' \in Leases /\ requested' \in Scopes
         /\ reuse' = (lease = current' /\ requested' \notin {"image","prefix"}
                     /\ (scope = "prefix" \/ scope = requested'))
         /\ UNCHANGED <<lease,scope>>
Commit == /\ current # 0 /\ requested # "image"
          /\ lease' = current /\ scope' = requested
          /\ current' = 0 /\ requested' = "none" /\ reuse' = FALSE
Fence == /\ lease' = 0 /\ scope' = "none" /\ current' = 0 /\ requested' = "none" /\ reuse' = FALSE
Next == Start \/ Commit \/ Fence
Isolation == reuse => (lease = current /\ lease # 0)
ValidReuse == reuse => (requested \notin {"image","prefix"} /\ scope \in {"prefix",requested})
Spec == Init /\ [][Next]_vars
Safe == [][(current # 0 /\ current' = 0 /\ lease' # 0) =>
            (lease' = current /\ scope' = requested /\ requested # "image")]_vars
====
