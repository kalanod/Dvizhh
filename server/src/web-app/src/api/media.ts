import { request } from "./client";
import type { DvizhEvent, Profile } from "../models";

export interface MediaConfig {
    max_bytes: number;
    max_pixels: number;
    formats: string[];
}

export interface UploadedMedia {
    id: string;
    content_url: string;
    content_type: string;
    size_bytes: number;
    width: number;
    height: number;
}

export const getMediaConfig = (signal?: AbortSignal) => request<MediaConfig>("/media/config", { signal });

export interface GalleryPhoto {
    id: string;
    content_url: string;
    uploaded_by_user_id: string;
    created_at: string;
    width: number | null;
    height: number | null;
    can_delete: boolean;
}

interface GalleryPage {
    items: GalleryPhoto[];
    can_upload: boolean;
    has_more: boolean;
}

export const getGallery = (eventId: string, offset: number, limit: number, signal?: AbortSignal) =>
    request<GalleryPage>(`/events/${eventId}/gallery`, { query: { offset, limit }, signal });

export const uploadGalleryPhoto = (eventId: string, file: File, signal?: AbortSignal) =>
    request<GalleryPhoto>(`/events/${eventId}/gallery`, { method: "POST", rawBody: file, signal });

export const deleteGalleryPhoto = (eventId: string, mediaId: string, signal?: AbortSignal) =>
    request<void>(`/events/${eventId}/gallery/${mediaId}`, { method: "DELETE", signal });

export const uploadImage = (userId: string, file: File) =>
    request<UploadedMedia>("/media", {
        method: "POST",
        rawBody: file,
        query: { user_id: userId, filename: file.name },
    });

export const setEventCover = (eventId: string, actorId: string, mediaId: string | null) =>
    request<DvizhEvent>(`/events/${eventId}/cover`, {
        method: "PUT",
        query: { actor_id: actorId },
        body: { media_id: mediaId },
    });

export const setAvatar = (userId: string, mediaId: string | null) =>
    request<Profile>(`/users/${userId}/avatar`, { method: "PUT", body: { media_id: mediaId } });
