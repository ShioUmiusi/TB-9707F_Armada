#define TEST_QEMU
#define main unused_pid1
#include "init.c"
#undef main
int main(void) {
    int result=prepare_ota();
    printf("selected=%d\n",result);
    return !result;
}
