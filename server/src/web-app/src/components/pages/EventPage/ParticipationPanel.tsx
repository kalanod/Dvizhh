import {useState} from "react";
import {useNavigate} from "react-router-dom";
import {errorText, joinEvent, leaveEvent, respondToInvitation, reviewParticipation} from "../../../api";
import {notifyInboxChanged, useCurrentUser} from "../../../hooks";
import type {DvizhEvent, ManagerAction, Participant, ParticipationStatus} from "../../../models";
import {Button, Input, Notice} from "../../ui";
import {PeopleList} from "../../widgets";
import {formatGoing, formatSeats, PARTICIPATION_LABELS, seatsLeft} from "../../../utils/format";

const labels: Record<ManagerAction, string> = {
    APPROVE: "Подтвердить заявку", REJECT: "Отклонить заявку", EXCLUDE: "Исключить",
    RESTORE: "Восстановить участие", REOPEN: "Вернуть в заявки",
    MARK_ATTENDED: "Посетил", MARK_NO_SHOW: "Не пришёл",
};

const groups: [ParticipationStatus, string][] = [
    ["REQUESTED", "Заявки"], ["GOING", "Участники"], ["INVITED", "Приглашённые"],
    ["ATTENDED", "Посетили"], ["NO_SHOW", "Не пришли"], ["REJECTED", "Отклонённые"],
];

interface ParticipationPanelProps {
    event: DvizhEvent;
    participants: Participant[] | undefined;
    participantsLoading: boolean;
    isOrganizer: boolean;
    onChanged: () => void;
}

/** Участие текущего пользователя, заявки и список участников. */
export const ParticipationPanel = ({
                                       event,
                                       participants,
                                       participantsLoading,
                                       isOrganizer,
                                       onChanged,
                                   }: ParticipationPanelProps) => {
    const navigate = useNavigate();
    const {userId} = useCurrentUser();
    const [reasons, setReasons] = useState<Record<string, string>>({});
    const [busy, setBusy] = useState(false);
    const [error, setError] = useState<string | null>(null);
    const [message, setMessage] = useState<string | null>(null);
    const seats = seatsLeft(event);
    const state = event.personal_state;
    const myStatus = state?.participation_status;
    const actions = state?.available_actions ?? [];

    const run = async (action: () => Promise<unknown>, success: string) => {
        setBusy(true);
        setError(null);
        setMessage(null);
        try {
            await action();
            setMessage(success);
            onChanged();
        } catch (err) {
            setError(errorText(err));
        } finally {
            setBusy(false);
        }
    };

    const renderAction = () => {
        if (myStatus === "REJECTED") {
            return <span className="text-h3 text-texterror">Заявка отклонена</span>;
        }
        if (event.status !== "PUBLISHED") {
            return <span className="text-h3 text-textsecondary">Запись на это событие закрыта.</span>;
        }
        if (!userId) {
            return (
                <Button state="hover1" onClick={() => navigate(`/login?next=/events/${event.id}`)}>
                    Войти, чтобы пойти
                </Button>
            );
        }
        const invitationId = state?.invitation_id;
        const respond = (accept: boolean) => invitationId && run(async () => {
            await respondToInvitation(invitationId, userId, accept);
            notifyInboxChanged();
        }, accept ? "Приглашение принято." : "Приглашение отклонено.");
        const request = actions.includes("REQUEST");
        const withdrawing = actions.includes("WITHDRAW");
        return <>
            {myStatus && myStatus !== "CANCELLED" && <span>{PARTICIPATION_LABELS[myStatus]}</span>}
            {invitationId && actions.includes("ACCEPT_INVITATION") &&
                <Button state="hover2" disabled={busy} onClick={() => respond(true)}>Принять приглашение</Button>}
            {invitationId && actions.includes("DECLINE_INVITATION") &&
                <Button state="hover1" disabled={busy} onClick={() => respond(false)}>Отклонить приглашение</Button>}
            {(withdrawing || actions.includes("LEAVE")) &&
                <Button state="hover1" disabled={busy}
                        onClick={() => run(() => leaveEvent(event.id, userId), "Участие отменено.")}>
                    {withdrawing ? "Отозвать заявку" : "Отменить участие"}
                </Button>}
            {!isOrganizer && (request || actions.includes("JOIN")) &&
                <Button state="hover2" disabled={busy}
                        onClick={() => run(() => joinEvent(event.id, userId), request ? "Заявка отправлена." : "Вы участвуете!")}>
                    {request ? "Подать заявку" : "Иду"}
                </Button>}
        </>;
    };

    return (
        <div className="flex w-full flex-col gap-[10px]">
            <div className="flex w-full flex-wrap items-center gap-2.5 rounded-lg bg-cards-surface p-4">
                <div className="flex flex-1 flex-col gap-1">
                    <span className="text-h2 text-textprimary">{formatGoing(event.participants_count)}</span>
                    {seats !== null && (
                        <span className={`text-duration ${seats === 0 ? "text-texterror" : "text-textsuccess"}`}>
                            {seats === 0 ? "мест нет" : `ещё ${formatSeats(seats)} из ${event.capacity}`}
                        </span>
                    )}
                </div>
                <div className="flex flex-wrap items-center gap-2.5">{renderAction()}</div>
                {message && !error && <span className="w-full text-small text-textsuccess">{message}</span>}
                {error && <Notice tone="error">{error}</Notice>}
            </div>

            {participantsLoading && !participants && <span>Загрузка...</span>}
            {groups.map(([status, title]) => {
                const members = participants?.filter((p) => p.status === status &&
                    (status === "GOING" || status === "ATTENDED" || p.user.id !== userId)) ?? [];
                if (!members.length && (status !== "GOING" || participantsLoading)) return null;
                return <div key={status} className="flex w-full flex-col gap-2.5 rounded-lg bg-cards-surface p-4">
                    <h2 className="text-h2 text-textprimary">{title} ({members.length})</h2>
                    <PeopleList emptyText="Пока никого"
                                people={members.map(({user, available_actions: allowed = []}) => ({
                                    user,
                                    note: user.id === event.organizer?.id ? "организатор" : undefined,
                                    actions: userId && allowed.length > 0 ? <>
                                        {allowed.includes("REJECT") && (
                                            <Input aria-label={`Причина отказа для ${user.display_name}`}
                                                   placeholder="Причина отказа (необязательно)" maxLength={500}
                                                   value={reasons[user.id] ?? ""}
                                                   onChange={(value) => setReasons((previous) => ({
                                                       ...previous,
                                                       [user.id]: value
                                                   }))}/>
                                        )}
                                        {allowed.map((action) => (
                                            <Button key={action} state={action === "APPROVE" ? "hover2" : "hover1"}
                                                    disabled={busy}
                                                    onClick={() => run(() => reviewParticipation(event.id, user.id, userId, action,
                                                        action === "REJECT" ? reasons[user.id]?.trim() || undefined : undefined), "Статус обновлён.")}>
                                                {labels[action]}
                                            </Button>
                                        ))}
                                    </> : undefined,
                                }))}/>
                </div>;
            })}
        </div>
    );
};
