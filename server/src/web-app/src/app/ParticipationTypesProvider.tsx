import type { ReactNode } from "react";
import { listParticipationTypes } from "../api";
import { useAsync, ParticipationTypesContext } from "../hooks";

export const ParticipationTypesProvider = ({ children }: { children: ReactNode }) => {
    const { data: types, loading, reload } = useAsync(listParticipationTypes, "participation-types");
    return (
        <ParticipationTypesContext.Provider value={{ types, loading, reload }}>
            {children}
        </ParticipationTypesContext.Provider>
    );
};
