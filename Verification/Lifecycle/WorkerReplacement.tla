--------------------- MODULE WorkerReplacement ---------------------
EXTENDS Naturals
CONSTANT Managed
VARIABLES phase, losses, replacements, live
vars == <<phase, losses, replacements, live>>
Init == /\ phase = "probe" /\ losses = 0 /\ replacements = 0 /\ live = TRUE
Move(p) == /\ phase' = p /\ UNCHANGED <<losses, replacements, live>>
Next == \/ /\ phase = "probe" /\ Move("ready")
        \/ /\ phase = "ready" /\ Move("active")
        \/ /\ phase = "active" /\ Move("ready")
        \/ /\ phase = "active" /\ phase' = "ready" /\ losses' = 0
           /\ replacements' = 0 /\ UNCHANGED live
        \/ /\ phase = "active" /\ Move("recycle")
        \/ /\ phase \in {"ready", "active"} /\ phase' = "retired"
           /\ losses' = losses + 1 /\ UNCHANGED <<replacements, live>>
        \/ /\ phase \in {"retired", "recycle"} /\ live /\ live' = FALSE
           /\ UNCHANGED <<phase, losses, replacements>>
        \/ /\ phase = "retired" /\ ~live /\ Managed /\ losses = 1
           /\ phase' = "probe" /\ live' = TRUE
           /\ replacements' = replacements + 1 /\ UNCHANGED losses
        \/ /\ phase = "recycle" /\ ~live /\ phase' = "probe" /\ live' = TRUE
           /\ UNCHANGED <<losses, replacements>>
        \/ /\ phase' = "stopped" /\ live' = FALSE /\ UNCHANGED <<losses, replacements>>
Bounded == replacements <= 1 /\ (~Managed => replacements = 0)
NoReplay == losses = 2 => phase \in {"retired","stopped"}
ReapFirst == [][(phase # "probe" /\ phase' = "probe") => ~live]_vars
FreshProbe == [][(phase \in {"retired","recycle"} /\ phase' # phase) =>
                   phase' \in {"probe","stopped"}]_vars
Spec == Init /\ [][Next]_vars
=================================================================
