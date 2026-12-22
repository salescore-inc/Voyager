--------------------- MODULE WorkerReplacement ---------------------
EXTENDS Naturals
CONSTANT Managed
VARIABLES phase, losses, replacements
vars == <<phase, losses, replacements>>
Init == /\ phase = "ready" /\ losses = 0 /\ replacements = 0
Next == \/ /\ phase = "ready" /\ phase' = "active"
           /\ UNCHANGED <<losses, replacements>>
        \/ /\ phase = "active" /\ phase' = "ready" /\ losses' = 0 /\ replacements' = 0
        \/ /\ phase = "active" /\ phase' = "retired" /\ losses' = losses + 1 /\ UNCHANGED replacements
        \/ /\ phase = "retired" /\ Managed /\ losses = 1
           /\ phase' = "probe" /\ replacements' = replacements + 1 /\ UNCHANGED losses
        \/ /\ phase = "probe" /\ phase' = "ready" /\ UNCHANGED <<losses, replacements>>
        \/ /\ phase' = "stopped" /\ UNCHANGED <<losses, replacements>>
Bounded == replacements <= 1 /\ (~Managed => replacements = 0)
NoReplay == losses = 2 => phase \in {"retired","stopped"}
Spec == Init /\ [][Next]_vars
=================================================================
