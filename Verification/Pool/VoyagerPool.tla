--------------------------- MODULE VoyagerPool ---------------------------
EXTENDS Naturals, FiniteSets
CONSTANTS Workers, Requests, Budget, Generations
VARIABLES state, epoch, booked, assignment, finished, pressure
vars == <<state, epoch, booked, assignment, finished, pressure>>
active == {w \in Workers: state[w] # "free"}
inflight == {r \in Requests: assignment[r] # 0}
busy(w) == {r \in Requests: assignment[r] = w}
Init ==
    /\ state = [w \in Workers |-> "free"] /\ epoch = [w \in Workers |-> 0]
    /\ booked = {} /\ assignment = [r \in Requests |-> 0]
    /\ finished = {} /\ pressure = FALSE

Reserve(w) ==
    /\ state[w] = "free" /\ epoch[w] < Generations /\ ~pressure
    /\ Cardinality(booked) < Budget
    /\ booked' = booked \cup {w} /\ state' = [state EXCEPT ![w] = "loading"]
    /\ epoch' = [epoch EXCEPT ![w] = @ + 1]
    /\ UNCHANGED <<assignment, finished, pressure>>

Move(w, dest) ==
    /\ CASE dest = "ready" -> state[w] = "loading" /\ ~pressure
         [] dest = "draining" -> state[w] \in {"loading","ready"}
         [] dest = "isolated" -> state[w] \in {"loading","ready","draining"}
    /\ state' = [state EXCEPT ![w] = dest]
    /\ UNCHANGED <<booked, assignment, epoch, finished, pressure>>

Assign(w,r) ==
    /\ state[w] = "ready" /\ ~pressure /\ busy(w) = {}
    /\ r \notin (finished \cup inflight)
    /\ assignment' = [assignment EXCEPT ![r] = w]
    /\ UNCHANGED <<state, epoch, booked, finished, pressure>>

Settle(w,e) ==
    /\ state[w] \in {"ready","draining"} /\ busy(w) # {}
    /\ e = epoch[w]
    /\ assignment' = [r \in Requests |-> IF r \in busy(w) THEN 0 ELSE assignment[r]]
    /\ finished' = finished \cup busy(w)
    /\ UNCHANGED <<state, epoch, booked, pressure>>

Reap(w,e) ==
    /\ state[w] = "isolated" \/ (state[w] = "draining" /\ busy(w) = {})
    /\ e = epoch[w]
    /\ state' = [state EXCEPT ![w] = "free"] /\ booked' = booked \ {w}
    /\ assignment' = [r \in Requests |-> IF r \in busy(w) THEN 0 ELSE assignment[r]]
    /\ finished' = finished \cup busy(w)
    /\ UNCHANGED <<epoch, pressure>>

Event(w,e) == Settle(w,e) \/ Reap(w,e) \/ (e # epoch[w] /\ UNCHANGED vars)
Next ==
    \/ \E w \in Workers :
          \/ Reserve(w) \/ Move(w,"ready") \/ Move(w,"draining") \/ Move(w,"isolated")
          \/ \E r \in Requests: Assign(w,r)
          \/ \E e \in 1..Generations: Event(w,e)
    \/ pressure' = ~pressure /\ UNCHANGED <<state, epoch, booked, assignment, finished>>

Safe ==
    /\ active = booked /\ Cardinality(booked) <= Budget
    /\ inflight \cap finished = {}
    /\ \A w \in Workers: Cardinality(busy(w)) <= 1
    /\ \A r \in inflight: state[assignment[r]] \in {"ready","draining","isolated"}

NoStaleEvent == [][\A w \in Workers, e \in 1..Generations:
    (e # epoch[w] /\ Event(w,e)) => UNCHANGED vars]_vars
NoBadAdmission == [][(/\ (pressure => booked' \subseteq booked /\ inflight' \subseteq inflight)
                       /\ \A r \in inflight' \ inflight: state[assignment'[r]] = "ready")]_vars
NoCrossRelease == [][\A w \in Workers, e \in 1..Generations:
    Event(w,e) => (\A x \in Workers \ {w}: busy(x)' = busy(x) /\ state'[x] = state[x])]_vars
=========================================================================
