from uuid import UUID

from sqlalchemy import event, or_
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import ORMExecuteState, with_loader_criteria

from ..models import Event
from ..models.enums import EventParticipationType

_PRIVATE_EVENTS_HIDDEN = "private_events_hidden"
_PRIVATE_EVENT_AUTHOR = "private_event_author"


def hide_private_events(session: AsyncSession) -> None:
    """Apply the Flutter event catalog to all ORM reads in this request."""
    session.info[_PRIVATE_EVENTS_HIDDEN] = True
    event.listen(session.sync_session, "do_orm_execute", _exclude_private_events)


def private_events_hidden(session: AsyncSession) -> bool:
    return session.info.get(_PRIVATE_EVENTS_HIDDEN, False)


def allow_author_private_events(session: AsyncSession, author_id: UUID | None) -> None:
    if private_events_hidden(session) and author_id is not None:
        session.info[_PRIVATE_EVENT_AUTHOR] = author_id


def _exclude_private_events(state: ORMExecuteState) -> None:
    if state.is_select and not (state.is_column_load or state.is_relationship_load):
        allowed = Event.participation_type != EventParticipationType.PRIVATE
        author_id = state.session.info.get(_PRIVATE_EVENT_AUTHOR)
        if author_id is not None:
            allowed = or_(allowed, Event.organizer_user_id == author_id)
        state.statement = state.statement.options(with_loader_criteria(
            Event,
            allowed,
            include_aliases=True,
        ))
