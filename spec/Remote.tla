---------------------------- MODULE Remote ----------------------------
\* counter-examples: RemoteFromMain RemoteCancel
\* anchored-by: tests/statique/190-file-de-fond-ci.sh remote_run_plays_its_own_commit
\* covers: tests/ci/distant.sh .github/workflows/file-de-fond.yml
(***************************************************************************)
(* The bench's remote template (tests/ci/distant.sh, assay C36) plays one  *)
(* bench line on GitHub: it publishes the caller's tree to the public      *)
(* repository, dispatches the workflow, waits for ITS run, then writes the *)
(* run's verdict as the verdict of the caller's tree.                      *)
(*                                                                         *)
(* Two callers may overlap (the background queue and a second bench, two  *)
(* trees published one after the other). Today's rules:                   *)
(*  - the run checks out the COMMIT its caller published (`PinCommit`),    *)
(*    never whatever `main` holds when the machine starts;                 *)
(*  - a dispatch never cancels another caller's run (`CancelOthers` off):  *)
(*    each run has its own machine, nothing on GitHub is shared.           *)
(* Each counter-example removes one rule and MUST fail by a violation.     *)
(***************************************************************************)
CONSTANTS Callers, None, PinCommit, CancelOthers

VARIABLES main, pc, run, played, said
vars == <<main, pc, run, played, said>>

\* Each caller's tree is published as its own commit, named after the caller.
Init ==
    /\ main = None
    /\ pc = [c \in Callers |-> "publish"]
    /\ run = [c \in Callers |-> "absent"]
    /\ played = [c \in Callers |-> None]
    /\ said = [c \in Callers |-> None]

Publish(c) ==
    /\ pc[c] = "publish"
    /\ main' = c
    /\ pc' = [pc EXCEPT ![c] = "dispatch"]
    /\ UNCHANGED <<run, played, said>>

\* GitHub's concurrency group with cancel-in-progress ends every other run of the group.
Dispatch(c) ==
    /\ pc[c] = "dispatch"
    /\ pc' = [pc EXCEPT ![c] = "wait"]
    /\ run' = [d \in Callers |->
                 IF d = c THEN "queued"
                 ELSE IF CancelOthers /\ run[d] \in {"queued", "running"} THEN "cancelled"
                 ELSE run[d]]
    /\ UNCHANGED <<main, played, said>>

\* The machine starts later: it checks out the pinned commit, or main as it is NOW.
Checkout(c) ==
    /\ run[c] = "queued"
    /\ run' = [run EXCEPT ![c] = "running"]
    /\ played' = [played EXCEPT ![c] = IF PinCommit THEN c ELSE main]
    /\ UNCHANGED <<main, pc, said>>

Finish(c) ==
    /\ run[c] = "running"
    /\ run' = [run EXCEPT ![c] = "done"]
    /\ UNCHANGED <<main, pc, played, said>>

\* The caller reads its own run: done = a verdict written for ITS tree; cancelled = unknown.
Read(c) ==
    /\ pc[c] = "wait"
    /\ run[c] \in {"done", "cancelled"}
    /\ pc' = [pc EXCEPT ![c] = "end"]
    /\ said' = [said EXCEPT ![c] = IF run[c] = "done" THEN "verdict" ELSE "unknown"]
    /\ UNCHANGED <<main, run, played>>

Done == \A c \in Callers : pc[c] = "end"

Next == \/ \E c \in Callers : Publish(c) \/ Dispatch(c) \/ Checkout(c) \/ Finish(c) \/ Read(c)
        \/ (Done /\ UNCHANGED vars)

Spec == Init /\ [][Next]_vars

\* A verdict written for a caller's tree was computed on that tree.
OwnTree == \A c \in Callers : said[c] = "verdict" => played[c] = c

\* A dispatched run is never ended by another caller's dispatch.
NoneCancelled == \A c \in Callers : run[c] # "cancelled"
=============================================================================
