import type {ReactNode} from "react";
import {useRef} from "react";
import {Button, type ButtonState} from "../Button";

type FileButtonProps = {
    children: ReactNode;
    accept?: string;
    state?: ButtonState;
    disabled?: boolean;
    className?: string;
} & (
    | { multiple?: false; onFile: (file: File) => void }
    | { multiple: true; onFile: (files: File[]) => void }
    );

/** Кнопка в стиле Button, открывающая выбор файла. */
export const FileButton = ({
                               children,
                               onFile,
                               multiple,
                               accept = "image/jpeg,image/png,image/webp",
                               state = "hover1",
                               disabled,
                               className,
                           }: FileButtonProps) => {
    const inputRef = useRef<HTMLInputElement>(null);

    return (
        <>
            <input
                ref={inputRef}
                type="file"
                multiple={multiple}
                accept={accept}
                hidden
                onChange={(e) => {
                    const files = Array.from(e.target.files ?? []);
                    // Сброс, чтобы повторный выбор того же файла снова вызвал onChange.
                    e.target.value = "";
                    if (!files.length) return;
                    if (multiple) onFile(files);
                    else onFile(files[0]);
                }}
            />
            <Button state={state} disabled={disabled} className={className} onClick={() => inputRef.current?.click()}>
                {children}
            </Button>
        </>
    );
};
