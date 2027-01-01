"""Explicit transitions. No clock or implicit promotion of participants."""
from collections.abc import Mapping
from dataclasses import dataclass
from enum import StrEnum
from typing import Literal

from dvizh_backend.database.models.enums import (
    EventParticipationType,
    EventStatus,
    InvitationStatus,
    OccurrenceStatus,
)
from dvizh_backend.database.models.enums import (
    ParticipationStatus as Status,
)


@dataclass(frozen=True)
class Graph[S, A]:
    edges: Mapping[S, Mapping[A, S]]

    def actions(self, state: S) -> tuple[A, ...]:
        return tuple(self.edges.get(state, {}))

    def target(self, state: S, action: A) -> S | None:
        return self.edges.get(state, {}).get(action)


EVENT = Graph({
    EventStatus.DRAFT: {"publish": EventStatus.PUBLISHED, "cancel": EventStatus.CANCELLED},
    EventStatus.PUBLISHED: {"cancel": EventStatus.CANCELLED},
})
OCCURRENCE = Graph({OccurrenceStatus.SCHEDULED: {"cancel": OccurrenceStatus.CANCELLED}})

INVITATION = Graph({
    InvitationStatus.PENDING: {
        "accept": InvitationStatus.ACCEPTED,
        "decline": InvitationStatus.DECLINED,
        "revoke": InvitationStatus.REVOKED,
    },
})


class ManagerAction(StrEnum):
    APPROVE = "APPROVE"
    REJECT = "REJECT"
    EXCLUDE = "EXCLUDE"
    RESTORE = "RESTORE"
    REOPEN = "REOPEN"
    MARK_ATTENDED = "MARK_ATTENDED"
    MARK_NO_SHOW = "MARK_NO_SHOW"


class MemberAction(StrEnum):
    JOIN = "JOIN"
    REQUEST = "REQUEST"
    WITHDRAW = "WITHDRAW"
    LEAVE = "LEAVE"
    ACCEPT_INVITATION = "ACCEPT_INVITATION"
    DECLINE_INVITATION = "DECLINE_INVITATION"


# INVITED is projected from the invitation, never stored twice.
type MemberState = Status | Literal["INVITED"] | None
OCCUPIED = (Status.GOING, Status.ATTENDED)

MANAGER = Graph({
    Status.REQUESTED: {
        ManagerAction.APPROVE: Status.GOING,
        ManagerAction.REJECT: Status.REJECTED,
    },
    Status.GOING: {
        ManagerAction.EXCLUDE: Status.REJECTED,
        ManagerAction.MARK_ATTENDED: Status.ATTENDED,
        ManagerAction.MARK_NO_SHOW: Status.NO_SHOW,
    },
    Status.REJECTED: {
        ManagerAction.RESTORE: Status.GOING,
        ManagerAction.REOPEN: Status.REQUESTED,
    },
    Status.ATTENDED: {ManagerAction.MARK_NO_SHOW: Status.NO_SHOW},
    Status.NO_SHOW: {ManagerAction.MARK_ATTENDED: Status.ATTENDED},
})

MEMBER = Graph({
    Status.CANCELLED: {MemberAction.JOIN: Status.GOING, MemberAction.REQUEST: Status.REQUESTED},
    "INVITED": {
        MemberAction.ACCEPT_INVITATION: Status.GOING,
        MemberAction.DECLINE_INVITATION: Status.CANCELLED,
    },
    Status.REQUESTED: {MemberAction.WITHDRAW: Status.CANCELLED},
    Status.GOING: {MemberAction.LEAVE: Status.CANCELLED},
})


def entry_action(kind: EventParticipationType, invited: bool) -> MemberAction:
    if invited:
        return MemberAction.ACCEPT_INVITATION
    return MemberAction.REQUEST if kind == EventParticipationType.REQUEST else MemberAction.JOIN


def member_state(status: Status | None, invited: bool) -> MemberState:
    if invited and status in (None, Status.CANCELLED, Status.REQUESTED):
        return "INVITED"
    return status


def active(event, occurrence) -> bool:
    return (
            event.status == EventStatus.PUBLISHED and event.deleted_at is None
            and occurrence.status == OccurrenceStatus.SCHEDULED
    )


def has_space(event, occurrence, count: int) -> bool:
    limit = occurrence.capacity_override
    if limit is None:
        limit = event.capacity
    return limit is None or count < limit


def member_actions(state: MemberState, event, occurrence, count: int) -> list[MemberAction]:
    if not active(event, occurrence):
        return []
    state = state or Status.CANCELLED
    actions = MEMBER.actions(state)
    if state == Status.CANCELLED:
        actions = (entry_action(event.participation_type, False),)
    return [
        action for action in actions
        if MEMBER.target(state, action) not in OCCUPIED or has_space(event, occurrence, count)
    ]


def manager_actions(status: Status, event, occurrence, count: int) -> list[ManagerAction]:
    if not active(event, occurrence):
        return []
    return [
        action for action in MANAGER.actions(status)
        if status in OCCUPIED or MANAGER.target(status, action) not in OCCUPIED
           or has_space(event, occurrence, count)
    ]
