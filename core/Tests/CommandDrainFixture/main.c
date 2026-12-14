#include <stdio.h>
#include <stdlib.h>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#include <stdint.h>
#include <wchar.h>
#include <windows.h>
#else
#include <time.h>
#include <unistd.h>
#endif

static int writeTail(void) {
    // Let the runner observe the leader's exit while both output pipes are still open.
#ifdef _WIN32
    Sleep(1200);
    if (_setmode(_fileno(stderr), _O_BINARY) == -1) return EXIT_FAILURE;
#else
    const struct timespec delay = {1, 200000000};
    nanosleep(&delay, NULL);
#endif
    if (fputs("tail", stdout) == EOF || fflush(stdout) == EOF) return EXIT_FAILURE;
    if (fputs("late\n", stderr) == EOF || fflush(stderr) == EOF) return EXIT_FAILURE;
    return EXIT_SUCCESS;
}

#ifdef _WIN32
static int startDescendant(void) {
    wchar_t executable[32768];
    const DWORD capacity = sizeof(executable) / sizeof(*executable);
    DWORD length = GetModuleFileNameW(NULL, executable, capacity);
    if (length == 0 || length == capacity) return EXIT_FAILURE;

    // Inherit a real handle to the leader so the child can wait even if the leader has already exited.
    HANDLE self = GetCurrentProcess();
    HANDLE leader;
    if (!DuplicateHandle(self, self, self, &leader, SYNCHRONIZE, TRUE, 0)) return EXIT_FAILURE;

    wchar_t command[64];
    swprintf(command, sizeof(command) / sizeof(*command), L"fixture %llu", (unsigned long long)(uintptr_t)leader);
    STARTUPINFOW startup = {
        .cb = sizeof(STARTUPINFOW),
        .dwFlags = STARTF_USESTDHANDLES,
        .hStdInput = GetStdHandle(STD_INPUT_HANDLE),
        .hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE),
        .hStdError = GetStdHandle(STD_ERROR_HANDLE),
    };
    PROCESS_INFORMATION child;
    BOOL started = CreateProcessW(executable, command, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &startup, &child);
    CloseHandle(leader);
    if (!started) return EXIT_FAILURE;
    CloseHandle(child.hThread);
    CloseHandle(child.hProcess);
    return EXIT_SUCCESS;
}

int main(int argc, char **argv) {
    if (argc == 2) {
        HANDLE leader = (HANDLE)(uintptr_t)strtoull(argv[1], NULL, 10);
        DWORD wait = WaitForSingleObject(leader, 15000);
        CloseHandle(leader);
        return wait == WAIT_OBJECT_0 ? writeTail() : EXIT_FAILURE;
    }
    if (fputs("leader:", stdout) == EOF || fflush(stdout) == EOF) return EXIT_FAILURE;
    return startDescendant();
}
#else
int main(void) {
    if (fputs("leader:", stdout) == EOF || fflush(stdout) == EOF) return EXIT_FAILURE;
    pid_t leader = getpid();
    pid_t descendant = fork();
    if (descendant < 0) return EXIT_FAILURE;
    if (descendant > 0) return EXIT_SUCCESS;

    const struct timespec checkInterval = {0, 10000000};
    while (getppid() == leader) nanosleep(&checkInterval, NULL);
    return writeTail();
}
#endif
