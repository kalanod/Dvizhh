type QueryValue = string | number | boolean | null | undefined;

interface RequestOptions {
    method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE";
    body?: unknown;
    rawBody?: Blob;
    query?: Record<string, QueryValue>;
    /** Отмена запроса, например когда пользователь ушёл со страницы. */
    signal?: AbortSignal;
    headers?: Record<string, string>;
}

export class ApiError extends Error {
    readonly status: number;

    constructor(message: string, status: number) {
        super(message);
        this.name = "ApiError";
        this.status = status;
    }
}

let refreshInFlight: Promise<boolean> | undefined;

async function renewSession(): Promise<boolean> {
    const options = {credentials: "same-origin" as const};
    // Another tab may already have renewed the shared cookies while we waited.
    const account = await fetch(new URL("/api/auth/me", window.location.origin), options);
    if (account.ok) return true;
    if (account.status !== 401) throw new ApiError("Сервис авторизации недоступен.", account.status);

    const response = await fetch(new URL("/api/auth/refresh", window.location.origin), {
        ...options,
        method: "POST",
        headers: {"X-Dvizh-Account": "1"},
    });
    if (response.status === 401) return false;
    if (!response.ok) throw new ApiError("Не удалось обновить сессию.", response.status);
    return true;
}

async function withSessionLock<T>(action: () => Promise<T>): Promise<T> {
    const locks = globalThis.navigator?.locks;
    return locks ? await locks.request("dvizh-auth-session", action) : action();
}

function refreshSession(): Promise<boolean> {
    refreshInFlight ??= withSessionLock(renewSession).finally(() => {
        refreshInFlight = undefined;
    });
    return refreshInFlight;
}

const sessionEndpoints = new Set(["/auth/login", "/auth/logout", "/auth/register", "/auth/refresh"]);

/** Запрос к backend через прокси web-app: все пути начинаются с /api. */
export async function request<T>(path: string, {
    method = "GET",
    body,
    rawBody,
    query,
    signal,
    headers
}: RequestOptions = {}): Promise<T> {
    const url = new URL(`/api${path}`, window.location.origin);
    for (const [key, value] of Object.entries(query ?? {})) {
        if (value !== undefined && value !== null && value !== "" && value !== false) {
            url.searchParams.set(key, String(value));
        }
    }

    let response: Response;
    try {
        const options: RequestInit = {
            method,
            credentials: "same-origin",
            signal,
            headers: {
                ...(method === "GET" ? {} : {"X-Dvizh-Account": "1"}),
                ...(rawBody !== undefined
                    ? {"Content-Type": "application/octet-stream"}
                    : body === undefined ? {} : {"Content-Type": "application/json"}),
                ...headers,
            },
            body: rawBody ?? (body === undefined ? undefined : JSON.stringify(body)),
        };
        response = path === "/auth/login" || path === "/auth/logout"
            ? await withSessionLock(() => fetch(url, options))
            : await fetch(url, options);
        if (response.status === 401 && !sessionEndpoints.has(path) && !signal?.aborted) {
            if (await refreshSession()) response = await fetch(url, options);
        }
    } catch (error) {
        if (signal?.aborted || error instanceof ApiError) throw error;
        throw new ApiError("Сервер недоступен. Проверьте подключение.", 0);
    }

    if (response.status === 204) {
        return undefined as T;
    }

    const payload: unknown = await response.json().catch(() => null);
    if (!response.ok) {
        throw new ApiError(errorMessage(payload, response.status), response.status);
    }
    return payload as T;
}

function errorMessage(payload: unknown, status: number): string {
    const detail = (payload as { detail?: unknown } | null)?.detail;

    if (status === 413) {
        return "Файл слишком большой.";
    }
    if (status === 415) {
        return "Формат не поддерживается: подойдут JPEG, PNG или WebP.";
    }

    if (detail === "Invalid email or password") return "Неверный email или пароль.";
    if (detail === "Invalid login or password") return "Неверный никнейм, почта или пароль.";
    if (detail === "Email is already registered") return "Этот email уже зарегистрирован. Войдите в аккаунт.";
    if (detail === "Username is already registered") return "Этот никнейм уже занят. Выберите другой или войдите в аккаунт.";
    if (detail === "Username or email is already registered") return "Никнейм или почта уже заняты. Выберите другие данные или войдите в аккаунт.";
    if (detail === "Authentication required") return "Войдите в аккаунт, чтобы продолжить.";
    if (detail === "Invalid current password") return "Текущий пароль указан неверно.";
    if (detail === "Account write forbidden") return "Не удалось подтвердить запрос. Обновите страницу и попробуйте снова.";
    if (detail === "Invalid password change request") return "Новый пароль не соответствует требованиям сервера: от 8 до 128 символов, минимум может быть увеличен.";
    if (detail === "Authentication service unavailable") return "Сервис авторизации недоступен. Попробуйте позже.";
    if (detail === "Administrator access required") return "Эти настройки доступны только администратору.";
    if (detail === "Catalog entry conflicts with an existing entry") return "Запись с таким названием или кодом уже существует.";
    if (detail === "Move or delete the category's tags first") return "Сначала перенесите или удалите тематики этой категории.";
    if (detail === "Tag is used by events; deactivate it instead") return "Тематика используется в мероприятиях. Отключите её вместо удаления.";
    if (detail === "Tag not found") return "Тематика не найдена.";
    if (detail === "Tag category not found") return "Категория тематик не найдена.";
    if (detail === "Choose at most five unique tags") return "Можно выбрать не больше пяти разных тематик.";
    if (detail === "One or more tags do not exist") return "Одна или несколько тематик больше не существуют.";
    if (detail === "Inactive tags cannot be newly assigned") return "Отключённые тематики нельзя выбрать для нового назначения.";

    if (typeof detail === "string") {
        return status === 502 ? "Backend недоступен. Попробуйте позже." : detail;
    }

    // Ошибки валидации FastAPI: [{ loc, msg, type }, ...]
    if (Array.isArray(detail)) {
        const messages = detail
            .map((item: { msg?: unknown; loc?: unknown }) => {
                const rawMessage = typeof item?.msg === "string" ? item.msg.replace(/^Value error, /, "") : "";
                const msg = rawMessage === "Tag IDs must be unique" ? "Тематики не должны повторяться." : rawMessage;
                const field = Array.isArray(item?.loc) ? item.loc.filter((part) => part !== "body").map((part) => part === "tag_ids" ? "тематики" : part === "tag_id" ? "тематика" : part).join(".") : "";
                return field && !msg.endsWith(".") ? `${field}: ${msg}` : msg;
            })
            .filter(Boolean);
        if (messages.length > 0) {
            return messages.join("; ");
        }
    }

    return `Ошибка сервера (${status}).`;
}

export const errorText = (error: unknown): string =>
    error instanceof Error ? error.message : "Что-то пошло не так.";
