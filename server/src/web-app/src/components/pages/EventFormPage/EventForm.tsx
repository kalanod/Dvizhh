import type {ReactNode} from "react";
import {useState} from "react";
import {errorText} from "../../../api";
import type {EventFormat, EventInput, ParticipationTypeId} from "../../../models";
import {Button, FormField, Input, Loader, Notice, Select, Textarea, Toggle} from "../../ui";
import {browserTimeZone, FORMAT_LABELS} from "../../../utils/format";
import {emptyForm, type EventFormState, formToInput, updateEventSchedule, validateForm} from "./formState";
import type {EventCoverChange} from "../../../utils/media";
import {EventCoverField} from "./EventCoverField";
import {EventLocationField} from "./EventLocationField";
import {EventTagField} from "./EventTagField";
import {useCurrentUser, useParticipationTypes} from "../../../hooks";


interface EventFormProps {
    title: string;
    submitLabel: string;
    initial?: EventFormState;
    allowDraft?: boolean;
    userId: string;
    initialCoverUrl?: string | null;
    retainedPrice?: string;
    onSubmit: (input: EventInput, cover: EventCoverChange, publish: boolean) => Promise<void>;
    onCancel: () => void;
}

const Section = ({title, children}: { title: string; children: ReactNode }) => (
    <fieldset className="flex min-w-0 flex-col gap-4 rounded-lg border-2 border-borderlight p-3 sm:p-4">
        <legend className="px-2 text-h3 text-textsecondary">{title}</legend>
        {children}
    </fieldset>
);

export const EventForm = ({
                              title,
                              submitLabel,
                              initial,
                              allowDraft,
                              userId,
                              initialCoverUrl,
                              retainedPrice,
                              onSubmit,
                              onCancel
                          }: EventFormProps) => {
    const [form, setForm] = useState<EventFormState>(() => initial ?? emptyForm());
    const [error, setError] = useState<string | null>(null);
    const [submitting, setSubmitting] = useState(false);
    const [cover, setCover] = useState<EventCoverChange>({kind: "keep"});
    const [coverError, setCoverError] = useState<string | null>(null);
    const [locationPending, setLocationPending] = useState(false);
    const [deviceTimezone] = useState(browserTimeZone);
    const {user} = useCurrentUser();
    const participation = useParticipationTypes();
    const selectedType = participation.types?.find(({id}) => id === form.participationType);
    const timezone = initial?.timezone ?? deviceTimezone;
    const timezoneHint = initial
        ? "Время в часовом поясе сохранённого события."
        : "Время указано по часовому поясу вашего браузера.";

    const set =
        <K extends keyof EventFormState>(key: K) =>
            (value: EventFormState[K]) =>
                setForm((prev) => ({...prev, [key]: value}));

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        if (submitting || coverError || !selectedType) return;
        if (locationPending) {
            setError("Дождитесь определения места.");
            return;
        }
        const problem = validateForm(form, timezone);
        if (problem) {
            setError(problem);
            return;
        }
        setSubmitting(true);
        setError(null);
        try {
            const publish = (e.nativeEvent as SubmitEvent).submitter?.getAttribute("data-action") !== "draft";
            await onSubmit(formToInput(form, timezone, retainedPrice), cover, publish);
        } catch (err) {
            setError(errorText(err));
            setSubmitting(false);
        }
    };

    return (
        <section className="flex w-full flex-col gap-5 rounded-lg bg-background p-[10px]">
            <form
                onSubmit={handleSubmit}
                noValidate
                className="flex w-full flex-col gap-5 rounded-lg bg-cards-surface p-4 sm:p-8"
            >
                <fieldset disabled={submitting} className="flex min-w-0 flex-col gap-5">
                    <div className="flex flex-col gap-1">
                        <h1 className="text-h1 text-textprimary">{title}</h1>
                        <p className="text-duration text-textsecondary">
                            Любой формат подойдёт: от концерта до «ищем четвёртого в теннис».
                        </p>
                    </div>

                    <Section title="Что за движ">
                        <EventCoverField
                            value={cover}
                            initialUrl={initialCoverUrl}
                            viewerId={userId}
                            disabled={submitting}
                            error={coverError}
                            onChange={setCover}
                            onError={setCoverError}
                        />
                        <FormField label="Название" htmlFor="title"
                                   hint="Добавьте #хештег, например #испанские_слизни: по нажатию на него можно найти события с таким же хештегом."
                                   required>
                            <Input id="title" maxLength={200} placeholder="Поход в Выборг" value={form.title}
                                   onChange={set("title")}/>
                        </FormField>
                        <FormField label="Описание" htmlFor="description">
                            <Textarea
                                id="description"
                                rows={5}
                                placeholder="Что будет, что взять с собой, кого ждём"
                                value={form.description}
                                onChange={set("description")}
                            />
                        </FormField>
                        <EventTagField selected={form.tags} initialTags={initial?.tags} disabled={submitting}
                                       onChange={set("tags")}/>
                    </Section>

                    <Section title="Когда">
                        <div className="grid gap-4 sm:grid-cols-2">
                            <FormField label="Начало" htmlFor="starts-at" required>
                                <Input id="starts-at" type="datetime-local" value={form.startsAt}
                                       onChange={(value) => setForm((previous) => updateEventSchedule(previous, {
                                           field: "startsAt",
                                           value
                                       }))}/>
                            </FormField>
                            <FormField label="Окончание" htmlFor="ends-at">
                                <Input
                                    id="ends-at"
                                    type="datetime-local"
                                    min={form.startsAt || undefined}
                                    value={form.endsAt}
                                    onChange={(value) => setForm((previous) => updateEventSchedule(previous, {
                                        field: "endsAt",
                                        value
                                    }))}
                                />
                            </FormField>
                        </div>
                        <Toggle label="Весь день" checked={form.isAllDay}
                                onChange={(value) => setForm((previous) => updateEventSchedule(previous, {
                                    field: "isAllDay",
                                    value
                                }))}/>
                        <p role="status" className="text-small text-textsecondary">{timezoneHint}</p>
                    </Section>

                    <Section title="Где">
                        <FormField label="Формат" htmlFor="format">
                            <Select<EventFormat> id="format" value={form.format} options={FORMAT_LABELS}
                                                 onChange={set("format")}/>
                        </FormField>

                        {form.format !== "ONLINE" && (
                            <EventLocationField
                                value={form.place}
                                profileCity={user?.id === userId ? user.city : null}
                                disabled={submitting}
                                onChange={set("place")}
                                onPendingChange={setLocationPending}
                            />
                        )}

                        {form.format !== "OFFLINE" && (
                            <FormField label="Ссылка на трансляцию" htmlFor="online-url" required>
                                <Input id="online-url" type="url" placeholder="https://" value={form.onlineUrl}
                                       onChange={set("onlineUrl")}/>
                            </FormField>
                        )}
                    </Section>

                    <Section title="Участие">
                        <FormField label="Мест" htmlFor="capacity" hint="Пусто — без лимита">
                            <Input id="capacity" type="number" min={1} inputMode="numeric" value={form.capacity}
                                   onChange={set("capacity")}/>
                        </FormField>
                        {participation.loading ? <Loader/> : participation.types?.length ? (
                            <FormField label="Тип участия" htmlFor="participation-type"
                                       hint={selectedType?.description}>
                                <Select<ParticipationTypeId>
                                    id="participation-type"
                                    value={form.participationType}
                                    options={Object.fromEntries(participation.types.map(({id, name}) => [id, name]))}
                                    onChange={set("participationType")}
                                />
                            </FormField>
                        ) : (
                            <>
                                <Notice tone="error">Не удалось загрузить типы участия.</Notice>
                                <Button state="hover1" onClick={participation.reload}>Повторить</Button>
                            </>
                        )}
                    </Section>

                    {error && <Notice tone="error">{error}</Notice>}

                    <div className="flex flex-wrap justify-end gap-2">
                        <Button state="hover1" onClick={onCancel}>
                            Отмена
                        </Button>
                        {allowDraft && <Button type="submit" action="draft" state="hover2"
                                               disabled={submitting || Boolean(coverError) || !selectedType}>Сохранить
                            черновик</Button>}
                        <Button type="submit" state="fixed1"
                                disabled={submitting || Boolean(coverError) || !selectedType}>
                            {submitting ? "Сохраняем событие и обложку…" : submitLabel}
                        </Button>
                    </div>
                </fieldset>
            </form>
        </section>
    );
};
