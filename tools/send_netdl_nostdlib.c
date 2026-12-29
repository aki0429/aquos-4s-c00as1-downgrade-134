typedef unsigned long ulong;
extern int eSysSendMessage(ulong, ulong, void *, ulong, long);
extern int eSysInitMessageQueue(ulong, const char *, ulong);

static void my_memset(void *p, int c, ulong n) {
    unsigned char *q = (unsigned char *)p;
    while (n--) *q++ = (unsigned char)c;
}
static long sys_write(int fd, const void *buf, ulong len) {
    register long r0 __asm__("r0") = fd;
    register long r1 __asm__("r1") = (long)buf;
    register long r2 __asm__("r2") = len;
    register long r7 __asm__("r7") = 4;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r7) : "memory");
    return r0;
}
static void sys_exit(int code) {
    register long r0 __asm__("r0") = code;
    register long r7 __asm__("r7") = 1;
    __asm__ volatile("svc #0" : : "r"(r0), "r"(r7) : "memory");
    for (;;) {}
}
static void puthex(long v) {
    char b[24];
    b[0]='r'; b[1]='e'; b[2]='t'; b[3]='=';
    for (int i=0;i<8;i++) {
        int d=(v >> (28-4*i)) & 0xf;
        b[4+i] = d<10 ? '0'+d : 'a'+d-10;
    }
    b[12]='\n';
    sys_write(1,b,13);
}

void _start(void) {
    unsigned char buf[64];
    my_memset(buf, 0, sizeof(buf));
    long r1 = eSysInitMessageQueue(0x2ea, "NETDL", 64);
    puthex(r1);
    long r2 = eSysSendMessage(0x2ea, 0x1016f, buf, 4, -1);
    puthex(r2);
    sys_exit(0);
}

