---- MODULE VoyagerCache ----
EXTENDS Naturals
VARIABLES owner, job, invalid, reused
vars == <<owner, job, invalid, reused>>
Scopes == {1,2,3}
Init == owner = 0 /\ job = 0 /\ invalid = FALSE /\ reused = FALSE
Start == /\ job = 0
         /\ \E s \in Scopes :
            /\ job' = s
            /\ reused' = (owner = s /\ ~invalid)
            /\ owner' = IF reused' THEN owner ELSE 0
            /\ invalid' = FALSE
Cancel == /\ invalid' = TRUE /\ UNCHANGED <<owner,job,reused>>
Drain == /\ job # 0 /\ owner' = IF invalid THEN 0 ELSE job
         /\ job' = 0 /\ reused' = FALSE /\ UNCHANGED invalid
Next == Start \/ Cancel \/ Drain
Isolation == job = 0 \/ owner = 0 \/ owner = job
ValidReuse == reused => (job # 0 /\ owner = job)
Fence == (invalid /\ Start) => ~reused'
Spec == Init /\ [][Next]_vars
Safe == [][Fence]_vars
====
