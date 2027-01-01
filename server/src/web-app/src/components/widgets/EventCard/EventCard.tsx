import {useState} from "react";
import {useNavigate} from "react-router-dom";
import {useCurrentUser, useParticipationTypes} from "../../../hooks";
import {EventTitle, Tag} from "../../ui";
import type {DvizhEvent} from "../../../models";
import {
    EVENT_STATUS_LABELS,
    FORMAT_LABELS,
    formatEventDate,
    formatGoing,
    formatPlace,
    formatPrice,
    formatSeats,
    seatsLeft,
} from "../../../utils/format";
import {EventCoverMicro} from "./EventCoverMicro";
import {PersonalToggles} from "./PersonalToggles";

interface EventCardProps {
    event: DvizhEvent;
    onTagClick?: (tag: string) => void;
    /** Вызывается после «В избранное» / «Не интересно» с обновлённой карточкой. */
    onPersonalChange?: (event: DvizhEvent) => void;
    /** В ленте скрытое событие сворачивается в строку с кнопкой «Вернуть». */
    collapseDismissed?: boolean;
    className?: string;
}

/** Карточка события в виде BookCard шаблона. */
export const EventCard = ({
                              event: initial,
                              onTagClick,
                              onPersonalChange,
                              collapseDismissed = false,
                              className = ""
                          }: EventCardProps) => {
    const navigate = useNavigate();
    const {userId} = useCurrentUser();
    // Ответ backend-а на переключатели действует, пока родитель не передал новую карточку.
    const [updated, setUpdated] = useState<{ from: DvizhEvent; to: DvizhEvent } | null>(null);
    const event = updated?.from === initial ? updated.to : initial;
    const seats = seatsLeft(event);
    const price = formatPrice(event);
    const {types} = useParticipationTypes();
    const participationType = types?.find(({id}) => id === event.participation_type);

    const handlePersonalChange = (next: DvizhEvent) => {
        setUpdated({from: initial, to: next});
        onPersonalChange?.(next);
    };

    if (collapseDismissed && event.personal_state?.is_dismissed) {
        return (
            <div
                className={`flex w-full flex-wrap items-center justify-between gap-2 rounded-lg bg-cards-surface/70 px-4 py-3 ${className}`}>
                <span className="min-w-0 truncate text-body text-textsecondary">
                    «{event.title}» скрыто из вашей ленты
                </span>
                <PersonalToggles event={event} onChange={handlePersonalChange}/>
            </div>
        );
    }

    return (
        <article
            className={`flex w-full cursor-pointer gap-[10px] rounded-lg bg-cards-surface p-3 sm:p-4 transition-all hover:scale-[1.01] hover:shadow-lg ${className}`}
            onClick={() => navigate(`/events/${event.id}`)}
        >
            <div
                className={`h-[96px] w-[64px] flex-shrink-0 sm:h-[128px] sm:w-[86px] ${event.cover_url ? "" : "max-sm:hidden"}`}>
                <EventCoverMicro startsAt={event.starts_at} timeZone={event.timezone} coverUrl={event.cover_url}
                                 viewerId={userId}/>
            </div>

            <div className="flex min-w-0 flex-1 flex-col justify-between gap-4">
                <div className="flex w-full flex-wrap gap-4">
                    <div className="flex min-w-[min(200px,100%)] flex-1 flex-col gap-2 py-1">
                        <h3 className="text-h3 break-words text-textprimary"><EventTitle title={event.title}/></h3>
                        <span className="text-duration text-textsecondary">{formatEventDate(event)}</span>
                        <span className="text-body text-textprimary">{formatPlace(event)}</span>
                        {event.organizer && (
                            <span
                                className="text-body text-textsecondary">Организатор: {event.organizer.display_name}</span>
                        )}
                    </div>

                    <div className="flex w-full flex-col gap-2 py-1 sm:w-[160px]">
                        {event.status !== "PUBLISHED" &&
                            <Tag label={EVENT_STATUS_LABELS[event.status]} variant="muted"/>}
                        {price !== null && <Tag label={price} variant="price"/>}
                        {event.format !== "OFFLINE" && <Tag label={FORMAT_LABELS[event.format]} variant="format"/>}
                        {participationType && participationType.id !== "OPEN" &&
                            <Tag label={participationType.name} variant="policy"/>}
                        <span className="text-small text-textsecondary">
                            {formatGoing(event.participants_count)}
                            {seats !== null && (seats === 0 ? " · мест нет" : ` · осталось ${formatSeats(seats)}`)}
                        </span>
                    </div>
                </div>

                {(event.tags.length > 0 || userId) && (
                    <div className="flex w-full flex-wrap items-center justify-between gap-2 py-1">
                        <div className="flex flex-wrap gap-1">
                            {event.tags.map((tag) => (
                                <Tag key={tag.id} label={tag.name} color={tag.category.color}
                                     onClick={onTagClick ? () => onTagClick(tag.id) : undefined}/>
                            ))}
                        </div>
                        <PersonalToggles event={event} onChange={handlePersonalChange}/>
                    </div>
                )}
            </div>
        </article>
    );
};
