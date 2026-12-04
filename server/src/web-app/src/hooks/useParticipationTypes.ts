import { createContext, useContext } from "react";
import type { ParticipationType } from "../models";

export const ParticipationTypesContext = createContext<{
    types?: ParticipationType[];
    loading: boolean;
    reload: () => void;
}>({ loading: true, reload: () => undefined });

export const useParticipationTypes = () => useContext(ParticipationTypesContext);
