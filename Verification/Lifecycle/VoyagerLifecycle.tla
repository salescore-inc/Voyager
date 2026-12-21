------------------------ MODULE VoyagerLifecycle ------------------------
EXTENDS FiniteSets, Naturals
CONSTANT Requests
VARIABLES phase, queue, lease, wire, control, cancelled, success, failed, stage
vars == <<phase, queue, lease, wire, control, cancelled, success, failed, stage>>
terminal == cancelled \cup success \cup failed

Init ==
    /\ phase = "serving" /\ stage = "idle"
    /\ queue = Requests /\ lease = {} /\ wire = {} /\ control = {}
    /\ cancelled = {} /\ success = {} /\ failed = {}

Reserve(r) ==
    /\ phase = "serving" /\ r \in queue /\ lease = {}
    /\ queue' = queue \ {r} /\ lease' = {r} /\ stage' = "reserved"
    /\ UNCHANGED <<phase, wire, control, cancelled, success, failed>>

BeginWrite ==
    /\ stage = "reserved"
    /\ wire' = lease /\ stage' = "sending"
    /\ UNCHANGED <<phase, queue, lease, control, cancelled, success, failed>>

Written ==
    /\ stage = "sending"
    /\ stage' = "sent"
    /\ control' = lease \cap cancelled
    /\ UNCHANGED <<phase, queue, lease, wire, cancelled, success, failed>>

Cancel(r) ==
    /\ r \in (queue \cup lease) \ terminal
    /\ cancelled' = cancelled \cup {r}
    /\ queue' = queue \ {r}
    /\ stage' = IF r \in lease /\ stage = "reserved" THEN "closing" ELSE stage
    /\ control' = IF stage = "sent" THEN control \cup ({r} \cap wire) ELSE control
    /\ UNCHANGED <<phase, lease, wire, success, failed>>

Ack(r) ==
    /\ r \in control
    /\ control' = control \ {r}
    /\ UNCHANGED <<phase, queue, lease, wire, cancelled, success, failed, stage>>

Done(r, ok) ==
    /\ stage = "sent" /\ r \in wire
    /\ wire' = wire \ {r} /\ stage' = "closing"
    /\ success' = IF ok THEN success \cup ({r} \ cancelled) ELSE success
    /\ failed' = IF ok THEN failed ELSE failed \cup ({r} \ cancelled)
    /\ UNCHANGED <<phase, queue, lease, control, cancelled>>

SessionClosed ==
    /\ lease # {} /\ stage = "closing" /\ wire = {} /\ control = {}
    /\ lease' = {} /\ stage' = "idle"
    /\ UNCHANGED <<phase, queue, wire, control, cancelled, success, failed>>

Stop ==
    /\ phase = "serving" /\ phase' = "draining"
    /\ cancelled' = cancelled \cup queue \cup (lease \ terminal)
    /\ stage' = IF stage = "reserved" THEN "closing" ELSE stage
    /\ control' = IF stage = "sent" THEN control \cup (wire \ cancelled) ELSE control
    /\ queue' = {}
    /\ UNCHANGED <<lease, wire, success, failed>>

Reaped ==
    /\ phase # "closed" /\ phase' = "closed" /\ stage' = "idle"
    /\ failed' = failed \cup (Requests \ terminal)
    /\ queue' = {} /\ lease' = {} /\ wire' = {} /\ control' = {}
    /\ UNCHANGED <<cancelled, success>>

Next ==
    \/ \E r \in Requests : Reserve(r) \/ Cancel(r) \/ Ack(r) \/ Done(r, TRUE) \/ Done(r, FALSE)
    \/ BeginWrite \/ Written \/ SessionClosed \/ Stop \/ Reaped
    \/ phase = "closed" /\ UNCHANGED vars

Safe ==
    /\ Cardinality(lease) <= 1
    /\ (stage = "idle") = (lease = {})
    /\ wire = (IF stage \in {"sending","sent"} THEN lease ELSE {})
    /\ control \subseteq (cancelled \cap lease)
    /\ (stage \in {"reserved","sending"} => control = {})
    /\ (stage = "reserved" => lease \cap terminal = {})
    /\ (stage = "closing" => lease \subseteq terminal)
    /\ queue \cap (lease \cup terminal) = {}
    /\ (success \cup failed) \cap (wire \cup cancelled) = {}
    /\ success \cap failed = {}
    /\ queue \cup lease \cup terminal = Requests
    /\ (phase # "serving" => queue = {} /\ lease \subseteq terminal)
    /\ (phase = "closed" => lease = {} /\ terminal = Requests)

NoEarlyRelease == [][(lease' # lease /\ lease # {} /\ phase' # "closed")
                        => (wire = {} /\ control = {} /\ stage = "closing")]_vars
FinalOnce == [][cancelled \subseteq cancelled' /\ success \subseteq success' /\ failed \subseteq failed']_vars
NoUnsentCancel == [][(control' \ control) \subseteq wire]_vars
=========================================================================
