from sqlalchemy import event
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import ORMExecuteState, with_loader_criteria

from ..models import Event
from ..models.enums import EventParticipationType

_PRIVATE_EVENTS_HIDDEN = "private_events_hidden"


def hide_private_events(session: AsyncSession) -> None:
    """Apply the Flutter event catalog to all ORM reads in this request."""
    session.info[_PRIVATE_EVENTS_HIDDEN] = True
    event.listen(session.sync_session, "do_orm_execute", _exclude_private_events)


def private_events_hidden(session: AsyncSession) -> bool:
    return session.info.get(_PRIVATE_EVENTS_HIDDEN, False)


def _exclude_private_events(state: ORMExecuteState) -> None:
    if state.is_select and not (state.is_column_load or state.is_relationship_load):
        state.statement = state.statement.options(with_loader_criteria(
            Event,
            Event.participation_type != EventParticipationType.PRIVATE,
            include_aliases=True,
        ))
