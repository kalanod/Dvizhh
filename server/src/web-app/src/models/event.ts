import type { UserSummary } from "./user";
import type { EventTag } from "./tag";

export type EventFormat = "OFFLINE" | "ONLINE" | "HYBRID";
export type EventPriceType = "FREE" | "PAID";
export type EventStatus = "DRAFT" | "PUBLISHED" | "CANCELLED" | "COMPLETED" | "ARCHIVED";
export type ParticipationTypeId = "OPEN" | "REQUEST" | "FRIENDS" | "PRIVATE";

export interface ParticipationType {
    id: ParticipationTypeId;
    name: string;
    description: string;
}
export type ParticipationStatus = "REQUESTED" | "GOING" | "REJECTED" | "CANCELLED" | "INVITED" | "ATTENDED" | "NO_SHOW";
export type ManagerAction = "APPROVE" | "REJECT" | "EXCLUDE" | "RESTORE" | "REOPEN" | "MARK_ATTENDED" | "MARK_NO_SHOW";
export type MemberAction = "JOIN" | "REQUEST" | "LEAVE" | "WITHDRAW" | "ACCEPT_INVITATION" | "DECLINE_INVITATION";

export interface EventPersonalState {
    is_favorite: boolean;
    is_dismissed: boolean;
    participation_status: ParticipationStatus | null;
    available_actions: MemberAction[];
    invitation_id: string | null;
}

// Decimal-поля backend сериализует строками.
export interface EventLocation {
    name: string | null;
    city: string | null;
    address_line: string | null;
    latitude: string | null;
    longitude: string | null;
}

/** Событие в формате EventDTO backend-а. */
export interface DvizhEvent {
    id: string;
    occurrence_id: string;
    slug: string;
    title: string;
    description: string;
    tags: EventTag[];
    starts_at: string;
    ends_at: string | null;
    timezone: string;
    is_all_day: boolean;
    format: EventFormat;
    location: EventLocation | null;
    online_url: string | null;
    price_type: EventPriceType;
    price: string;
    currency: "RUB";
    capacity: number | null;
    participants_count: number;
    status: EventStatus;
    participation_type: ParticipationTypeId;
    organizer: UserSummary | null;
    published_at: string | null;
    created_at: string;
    cover_media_id: string | null;
    cover_url: string | null;
    personal_state: EventPersonalState | null;
}

export interface EventLocationInput {
    name: string | null;
    city: string | null;
    address_line: string | null;
    latitude: string | null;
    longitude: string | null;
}

/** Тело PUT /api/events/{id} (UpdateEventDTO). */
export interface EventInput {
    title: string;
    description: string;
    tag_ids: string[];
    starts_at: string;
    ends_at: string | null;
    timezone: string;
    is_all_day: boolean;
    format: EventFormat;
    location: EventLocationInput | null;
    online_url: string | null;
    price: string;
    capacity: number | null;
    participation_type: ParticipationTypeId;
}

/** Тело POST /api/events (CreateEventDTO). */
export interface CreateEventInput extends EventInput {
    organizer_id: string;
}

export interface Participant {
    user: UserSummary;
    status: ParticipationStatus;
    available_actions: ManagerAction[];
}

/** Общие сортировки публичной ленты и географической выдачи. */
export type EventSort = "relevance" | "novelty" | "title" | "distance" | "start";

/** Параметры ленты GET /api/events. */
export interface EventFilters {
    q?: string;
    tagId?: string;
    from?: string;
    to?: string;
    availableOnly?: boolean;
    friendsOf?: string;
    /** Без sort сервер сортирует по новизне. */
    sort?: EventSort;
    /** Точка для sort=distance; без неё берётся точка из профиля viewerId. */
    latitude?: number;
    longitude?: number;
    viewerId?: string | null;
    offset?: number;
    limit?: number;
}
