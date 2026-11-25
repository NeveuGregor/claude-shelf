/**
 * Serializes tasks on the same path: two parallel Edits on one file must
 * not interleave conversion and restoration.
 */
export class PathLock {
    private readonly tails = new Map<string, Promise<unknown>>();

    /**
     * @param path serialization key
     * @param task task started once the previous ones on this path are done
     * @returns the task's result
     */
    async run<T>(path: string, task: () => Promise<T>): Promise<T> {
        const previous = this.tails.get(path) ?? Promise.resolve();
        const current = previous.then(task, task);
        // The tail must never reject, otherwise the next task would inherit
        // the error of a task that has nothing to do with it.
        const tail = current.catch(() => undefined);
        this.tails.set(path, tail);
        try {
            return await current;
        } finally {
            if (this.tails.get(path) === tail) {
                this.tails.delete(path);
            }
        }
    }
}
