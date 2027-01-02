from enum import IntEnum, StrEnum


class MapMarkerPriority(IntEnum):
    """Read projection priority; not a persisted PostgreSQL enum."""

    DEFAULT = 0
    GOING = 1
    ORGANIZER = 2
    FAVORITE = 3


class ProfileStatus(StrEnum):
    ACTIVE = "ACTIVE"
    SUSPENDED = "SUSPENDED"
    DELETED = "DELETED"


class OrganizationRole(StrEnum):
    OWNER = "OWNER"
    ADMIN = "ADMIN"
    EDITOR = "EDITOR"


class EventOrigin(StrEnum):
    USER = "USER"
    ORGANIZATION = "ORGANIZATION"
    EXTERNAL = "EXTERNAL"


class EventStatus(StrEnum):
    DRAFT = "DRAFT"
    PUBLISHED = "PUBLISHED"
    CANCELLED = "CANCELLED"
    COMPLETED = "COMPLETED"
    ARCHIVED = "ARCHIVED"


class EventParticipationType(StrEnum):
    OPEN = "OPEN"
    REQUEST = "REQUEST"
    FRIENDS = "FRIENDS"
    PRIVATE = "PRIVATE"


PUBLIC_PARTICIPATION_TYPES = (EventParticipationType.OPEN, EventParticipationType.REQUEST)


class EventFormat(StrEnum):
    OFFLINE = "OFFLINE"
    ONLINE = "ONLINE"
    HYBRID = "HYBRID"


class EventPriceType(StrEnum):
    FREE = "FREE"
    PAID = "PAID"


class EventManagerRole(StrEnum):
    OWNER = "OWNER"
    MANAGER = "MANAGER"


class OccurrenceStatus(StrEnum):
    SCHEDULED = "SCHEDULED"
    CANCELLED = "CANCELLED"
    COMPLETED = "COMPLETED"


class ParticipationStatus(StrEnum):
    REQUESTED = "REQUESTED"
    GOING = "GOING"
    REJECTED = "REJECTED"
    CANCELLED = "CANCELLED"
    ATTENDED = "ATTENDED"
    NO_SHOW = "NO_SHOW"


class InvitationStatus(StrEnum):
    PENDING = "PENDING"
    ACCEPTED = "ACCEPTED"
    DECLINED = "DECLINED"
    REVOKED = "REVOKED"
    EXPIRED = "EXPIRED"


class FriendshipStatus(StrEnum):
    PENDING = "PENDING"
    ACCEPTED = "ACCEPTED"
    DECLINED = "DECLINED"
    REMOVED = "REMOVED"


class MediaStatus(StrEnum):
    UPLOADING = "UPLOADING"
    READY = "READY"
    FAILED = "FAILED"
    DELETED = "DELETED"


class EventMediaRole(StrEnum):
    COVER = "COVER"
    GALLERY = "GALLERY"


class StoryStatus(StrEnum):
    DRAFT = "DRAFT"
    PUBLISHED = "PUBLISHED"
    ARCHIVED = "ARCHIVED"


class InteractionType(StrEnum):
    IMPRESSION = "IMPRESSION"
    OPEN = "OPEN"
    FAVORITE_ADD = "FAVORITE_ADD"
    FAVORITE_REMOVE = "FAVORITE_REMOVE"
    NOT_INTERESTED = "NOT_INTERESTED"
    JOIN_CLICK = "JOIN_CLICK"
    REQUEST_SUBMITTED = "REQUEST_SUBMITTED"
    REQUEST_ACCEPTED = "REQUEST_ACCEPTED"
    REQUEST_REJECTED = "REQUEST_REJECTED"
    PARTICIPATION_CANCELLED = "PARTICIPATION_CANCELLED"
    EXTERNAL_LINK_CLICK = "EXTERNAL_LINK_CLICK"
