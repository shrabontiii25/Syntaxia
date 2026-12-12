import {
    fromEvent,
    map,
    merge,
    scan,
    startWith,
    switchMap,
    filter,
    type Observable,
} from "rxjs";
import { fromFetch } from "rxjs/fetch";
import { Action, Output, State } from "./types";

const modelInput = document.getElementById(
    "model-input",
) as HTMLTextAreaElement;

const runButton = document.getElementById("run-model")!;

const saveButton = document.getElementById("save-solution")!;

const outputEl = document.getElementById("model-output") as HTMLOutputElement;

const initialState: State = {
    model: "",
    run: false,
    save: false,
};

const initialOutput: Output = {
    result: "",
    error: "",
};

const modelInput$: Observable<Action<State>> = fromEvent(
    modelInput,
    "input",
).pipe(
    map(event => (event.target as HTMLTextAreaElement).value),
    map(value => state => ({
        ...state,
        model: value,
        run: false,
        save: false,
    })),
);

const run$: Observable<Action<State>> = fromEvent(runButton, "click").pipe(
    map(() => state => ({
        ...state,
        run: true,
        save: false,
    })),
);

// Clicking Save asks the backend to solve the model and save the solution.
const save$: Observable<Action<State>> = fromEvent(saveButton, "click").pipe(
    map(() => state => ({
        ...state,
        run: false,
        save: true,
    })),
);

const escapeHtml = (text: string): string =>
    text.replace(
        /[&<>"]/g,
        c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!,
    );

const note = (cls: string, text: string): string =>
    `<p class="note ${cls}">${escapeHtml(text)}</p>`;

// One inventory-style slot per variable in a {name: value} object.
const slots = (vars: Record<string, string>): string =>
    Object.entries(vars)
        .map(
            ([name, value]) =>
                `<div class="slot"><b>${escapeHtml(name)}</b>` +
                `<span>${escapeHtml(value)}</span></div>`,
        )
        .join("");

// Turn the backend's output into the HTML shown in the Solution panel.
function renderOutput(output: Output): string {
    if (output.error) return note("err", output.error);
    if (output.result === "") return note("hint", "Nothing cast yet.");
    if (output.result.startsWith("Saved")) return note("ok", output.result);
    try {
        return slots(JSON.parse(output.result));
    } catch {
        return note("", output.result);
    }
}

function getOutput(state: State): Observable<Action<Output>> {
    const body = new URLSearchParams();
    body.set("model", state.model);

    return fromFetch<
        Readonly<{ result: string } | { error: string } | { saved: string }>
    >(state.save ? "/api/save" : "/api/minizinc", {
        method: "POST",
        headers: {
            "Content-Type": "application/x-www-form-urlencoded",
        },
        body: body.toString(),
        selector: res => res.json(),
    }).pipe(
        map(res => {
            if ("error" in res) {
                return () => ({ result: "", error: res.error });
            }
            if ("saved" in res) {
                return () => ({ result: `Saved to ${res.saved}`, error: "" });
            }
            return () => ({ result: JSON.stringify(res), error: "" });
        }),
    );
}

function main() {
    const state$ = merge(modelInput$, run$, save$).pipe(
        scan((state, action) => action(state), initialState),
        startWith(initialState),
    );
    state$.subscribe(console.log);

    const output$ = state$.pipe(
        filter(state => state.run || state.save),
        switchMap(getOutput),
        scan((output, action) => action(output), initialOutput),
        startWith(initialOutput),
    );

    output$.subscribe(output => {
        console.log(output);
        outputEl.innerHTML = renderOutput(output);
    });
}

if (typeof window !== "undefined") {
    window.addEventListener("load", main);
}