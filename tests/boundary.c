// Test-only entry point. Never linked into the plugin runner.
#define main production_main
#include "../commands/runner.c"
#undef main

int main(int argc, char **argv) {
    if (argc < 3) return 1;
    int fd = open(argv[1],O_PATH|O_DIRECTORY);
    CHECK(fd);
    selected_path = argv[1];
    argv[1] = "busybox";
    return supervise(fd, argv+1);
}
