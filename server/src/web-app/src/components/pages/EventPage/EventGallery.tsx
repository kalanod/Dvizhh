import {useEffect, useRef, useState} from "react";
import {
    ApiError,
    deleteGalleryPhoto,
    errorText,
    type GalleryPhoto,
    getGallery,
    getMediaConfig,
    uploadGalleryPhoto,
} from "../../../api";
import {useAsync} from "../../../hooks";
import {validateCoverFile} from "../../../utils/media";
import {Button, FileButton, ImageViewer, Loader, Notice} from "../../ui";

const pageSize = 24;
const denied = (error: unknown) => error instanceof ApiError && [401, 403].includes(error.status);

function Photo({photo, number, disabled, onDelete}: {
    photo: GalleryPhoto;
    number: number;
    disabled: boolean;
    onDelete: () => void;
}) {
    const [failed, setFailed] = useState(false);
    const title = `Фото ${number}`;
    return (
        <div className="relative aspect-square overflow-hidden rounded-lg bg-secondary">
            <ImageViewer src={photo.content_url} alt={title} className="h-full w-full">
                {failed
                    ? <span className="text-body text-textsecondary">Фото недоступно</span>
                    : <img className="h-full w-full object-cover" loading="lazy" src={photo.content_url}
                           alt={title} onError={() => setFailed(true)}/>}
            </ImageViewer>
            {photo.can_delete && (
                <button type="button" disabled={disabled} onClick={onDelete}
                        className="absolute top-1 right-1 flex size-10 cursor-pointer items-center justify-center rounded-full bg-black/60 text-white hover:bg-black/80 disabled:opacity-50"
                        aria-label={`Удалить фото ${number}`} title="Удалить фото">
                    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor"
                         strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                        <path d="M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7"/>
                    </svg>
                </button>
            )}
        </div>
    );
}

export function EventGallery({eventId}: { eventId: string }) {
    const [offset, setOffset] = useState(0);
    const [progress, setProgress] = useState("");
    const [error, setError] = useState("");
    const operation = useRef<AbortController | null>(null);
    const gallery = useAsync((signal) => getGallery(eventId, offset, pageSize, signal), `${eventId}:${offset}`);
    const {data, reload} = gallery;

    useEffect(() => {
        const refresh = () => {
            if (!document.hidden && !operation.current) reload();
        };
        document.addEventListener("visibilitychange", refresh);
        return () => {
            document.removeEventListener("visibilitychange", refresh);
            operation.current?.abort();
        };
    }, [reload]);

    if (denied(gallery.error)) return null;

    const change = async (action: (signal: AbortSignal) => Promise<void>) => {
        if (operation.current) return;
        const controller = new AbortController();
        operation.current = controller;
        setError("");
        try {
            await action(controller.signal);
        } catch (err) {
            if (!controller.signal.aborted) setError(denied(err) ? "Недостаточно прав." : errorText(err));
        } finally {
            operation.current = null;
            if (!controller.signal.aborted) {
                setProgress("");
                reload();
            }
        }
    };

    const upload = (files: File[]) => change(async (signal) => {
        setProgress("Подготовка фото…");
        const config = await getMediaConfig(signal);
        const failures: string[] = [];
        for (const [index, file] of files.entries()) {
            signal.throwIfAborted();
            setProgress(`Загрузка ${index + 1} из ${files.length}…`);
            const invalid = validateCoverFile(file, config);
            if (invalid) {
                failures.push(`${file.name} — ${invalid}`);
                continue;
            }
            try {
                await uploadGalleryPhoto(eventId, file, signal);
            } catch (err) {
                if (denied(err) || signal.aborted) throw err;
                failures.push(`${file.name} — ${errorText(err)}`);
            }
        }
        if (failures.length < files.length) setOffset(0);
        setError(failures.join("\n"));
    });

    const remove = (id: string) => {
        if (!window.confirm("Удалить фотографию из галереи события?")) return;
        void change(async (signal) => {
            setProgress("Удаление фото…");
            await deleteGalleryPhoto(eventId, id, signal);
            if (offset > 0 && data?.items.length === 1) setOffset(offset - pageSize);
        });
    };

    const busy = Boolean(progress);
    return (
        <section aria-label="Галерея события"
                 className="flex w-full flex-col gap-4 rounded-lg bg-cards-surface p-4 sm:p-8">
            <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                    <h2 className="text-h2 text-textprimary">Галерея</h2>
                    <p className="text-body text-textsecondary">Фото видят только участники и организатор.</p>
                </div>
                {data?.can_upload && <FileButton multiple onFile={upload} disabled={busy}>Добавить фото</FileButton>}
            </div>
            {gallery.loading && <Loader text="Загрузка галереи…"/>}
            {gallery.error != null && <>
                <Notice tone="error">{errorText(gallery.error)}</Notice>
                <Button onClick={reload}>Повторить</Button>
            </>}
            {error && <Notice tone="error" className="break-all whitespace-pre-line">{error}</Notice>}
            {progress && <p role="status" className="text-body text-textprimary">{progress}</p>}
            {data && (data.items.length > 0
                ? <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6">
                    {data.items.map((photo, index) => <Photo key={photo.id} photo={photo}
                                                             number={offset + index + 1} disabled={busy}
                                                             onDelete={() => remove(photo.id)}/>)}
                </div>
                :
                <p className="text-body text-textprimary">{offset ? "На этой странице больше нет фото." : "Пока нет фотографий."}</p>)}
            {data && (offset > 0 || data.has_more) && (
                <div className="flex flex-wrap justify-between gap-2">
                    <Button disabled={busy || !offset} onClick={() => setOffset(offset - pageSize)}>Назад</Button>
                    <Button disabled={busy || !data.has_more}
                            onClick={() => setOffset(offset + pageSize)}>Далее</Button>
                </div>
            )}
        </section>
    );
}
