---- MODULE ReservationBuggy_props ----
\* Hand-written. nimony-statemodel never overwrites this file.
EXTENDS ReservationBuggy, Naturals, FiniteSets

\* At most one user holds the confirmed reservation of the slot.
AtMostOneConfirmed ==
    Cardinality({u \in Users : status[u] = "Confirmed"}) <= 1

====
