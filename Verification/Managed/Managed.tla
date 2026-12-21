---------------- MODULE Managed ----------------
EXTENDS Naturals, FiniteSets
CONSTANT Independent
VARIABLES owners, phase, pending, leases, acquired, attempts
vars == <<owners, phase, pending, leases, acquired, attempts>>
IDs == {1,2}
Init == /\ owners = {1} /\ phase = "occupied" /\ attempts = 3
        /\ pending = {} /\ leases = {} /\ acquired = FALSE
Stop == /\ owners' = {} /\ phase' = "closed" /\ pending' = {} /\ leases' = {}
        /\ UNCHANGED <<acquired, attempts>>
Next ==
    \/ /\ phase = "occupied" /\ attempts > 0
       /\ attempts' = attempts - 1 /\ phase' \in {"occupied","available"}
       /\ owners' = IF phase' = "occupied" THEN owners ELSE {}
       /\ UNCHANGED <<pending, leases, acquired>>
    \/ /\ phase = "available" /\ attempts > 0 /\ phase' = "listening"
       /\ owners = {} /\ owners' \in {{1}, {2}}
       /\ UNCHANGED <<pending, leases, acquired, attempts>>
    \/ /\ phase = "listening"
       /\ \/ /\ ~Independent /\ ~acquired /\ Stop
          \/ \E i \in IDs:
             \/ /\ i \notin (pending \cup leases) /\ pending' = pending \cup {i}
                /\ UNCHANGED <<owners, phase, leases, acquired, attempts>>
             \/ /\ i \in pending /\ pending' = pending \ {i}
                /\ UNCHANGED <<owners, phase, leases, acquired, attempts>>
             \/ /\ i \in pending /\ pending' = pending \ {i}
                /\ leases' = leases \cup {i} /\ acquired' = TRUE
                /\ UNCHANGED <<owners, phase, attempts>>
             \/ /\ i \in leases
                /\ IF leases = {i} /\ ~Independent THEN Stop
                   ELSE /\ leases' = leases \ {i}
                        /\ UNCHANGED <<owners, phase, pending, acquired, attempts>>
    \/ /\ (phase = "closed" \/ attempts = 0) /\ UNCHANGED vars
Safe == /\ Cardinality(owners) <= 1
        /\ (phase = "listening" => Cardinality(owners) = 1)
        /\ pending \cap leases = {}
        /\ (leases # {} => (acquired /\ phase = "listening"))
        /\ (phase = "closed" => (~Independent /\ pending = {} /\ leases = {}))
        /\ (~Independent /\ acquired /\ leases = {} => phase = "closed")
        /\ (phase = "available" /\ attempts > 0 => ENABLED (Next /\ phase' = "listening"))
=================================================
