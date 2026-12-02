import { useState } from "react";
import { errorText, listSessions, revokeSession } from "../../../api";
import { useAsync, useCurrentUser } from "../../../hooks";
import { Button, Notice } from "../../ui";

const dateFormat = new Intl.DateTimeFormat("ru-RU", { dateStyle: "medium", timeStyle: "short" });

export const AccountSessions = () => {
    const sessions = useAsync(listSessions, "account-sessions");
    const { signOut } = useCurrentUser();
    const [busy, setBusy] = useState(false);
    const [error, setError] = useState<string | null>(null);

    const revoke = async (id: string) => {
        setBusy(true);
        setError(null);
        try {
            await revokeSession(id);
            sessions.reload();
        } catch (failure) {
            setError(errorText(failure));
        } finally {
            setBusy(false);
        }
    };

    return (
        <section className="flex w-full flex-col gap-3 rounded-lg bg-cards-surface p-4 sm:p-8">
            <h2 className="text-h2 text-textprimary">Активные сессии</h2>
            {sessions.loading && <span className="text-textsecondary">Загрузка…</span>}
            {sessions.error !== undefined && (
                <div className="flex flex-col items-start gap-2">
                    <Notice tone="error">{errorText(sessions.error)}</Notice>
                    <Button onClick={sessions.reload}>Повторить</Button>
                </div>
            )}
            {error && <Notice tone="error">{error}</Notice>}
            {sessions.data?.length === 0 && (
                <p className="text-textsecondary">Список пуст. Сессия появится после нового входа.</p>
            )}
            {sessions.data && sessions.data.length > 0 && (
                <ul className="flex flex-col gap-3">
                    {sessions.data.map((session) => (
                        <li key={session.id} className="flex flex-wrap items-center justify-between gap-2">
                            <div>
                                <span className="text-textprimary">
                                    {session.current ? "Этот браузер" : session.client === "mobile" ? "Приложение" : "Браузер"}
                                </span>
                                <p className="text-small text-textsecondary">
                                    Вход {dateFormat.format(new Date(session.created_at))}
                                </p>
                            </div>
                            <Button disabled={busy} onClick={session.current ? signOut : () => void revoke(session.id)}>
                                {session.current ? "Выйти" : "Завершить"}
                            </Button>
                        </li>
                    ))}
                </ul>
            )}
        </section>
    );
};
