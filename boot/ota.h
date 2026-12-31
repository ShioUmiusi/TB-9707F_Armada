/* Included by the common init. All paths below refer to the mounted userdata. */
#include <stdlib.h>
#include <sys/wait.h>
#include <limits.h>
#include <stdbool.h>
#define BASE "/newroot/var/lib/tb9707f/ota35"
#define STAGE BASE "/stage"
#define DEPLOY STAGE "/ostree/deploy/armada/deploy/"
#define DST "/ota/sysroot"
#define BOARD "/usr/lib/armada/devices/lenovo-tb9707f.conf"

static bool trusted(const char *p, mode_t type)
{
    struct stat st;
    return !lstat(p,&st) && (st.st_mode&S_IFMT)==type && !st.st_uid && !(st.st_mode&022);
}
static bool exact(const char *p, const char *expected)
{
    char b[64];
    if (!trusted(p,S_IFREG)) return false;
    int fd=open(p,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return false;
    ssize_t n=read(fd,b,sizeof b);
    close(fd);
    return n==(ssize_t)strlen(expected) && !memcmp(b,expected,n);
}
static bool armada(const char *root)
{
    char *path=NULL, line[256];
    if (asprintf(&path,"%s/usr/lib/os-release",root)<0) return false;
    FILE *f=trusted(path,S_IFREG)?fopen(path,"re"):NULL;
    free(path);
    if (!f) return false;
    bool match=false;
    while (fgets(line,sizeof line,f))
        if (!strncmp(line,"ID=",3)) {
            match=!strcmp(line,"ID=armada\n") || !strcmp(line,"ID=\"armada\"\n");
            break;
        }
    fclose(f);
    if (!match || asprintf(&path,"%s" BOARD,root)<0) return false;
    match=trusted(path,S_IFREG);
    free(path);
    return match;
}
static bool select_target(char *deploy, char *arg, bool *trial)
{
    /* Never follow a redirected staging hierarchy or probe an Ubuntu deployment. */
    if (!armada("/newroot")) return false;
    const char *dirs[]={"/newroot","/newroot/var","/newroot/var/lib",
        "/newroot/var/lib/tb9707f",BASE,STAGE,STAGE "/ostree",
        STAGE "/ostree/deploy", STAGE "/ostree/deploy/armada",
        STAGE "/ostree/deploy/armada/deploy",STAGE "/boot","/newroot/var/home"};
    for (size_t i=0;i<sizeof dirs/sizeof *dirs;i++)
        if (!trusted(dirs[i],S_IFDIR)) return false;
    *trial=exact(BASE "/activate","trial-v1\n");
    if (!*trial && !exact(BASE "/activate","enabled-v1\n")) return false;
    char path[PATH_MAX],line[4096];
    if (!realpath(STAGE "/boot/loader/entries",path) ||
        (strcmp(path,STAGE "/boot/loader.0/entries") &&
         strcmp(path,STAGE "/boot/loader.1/entries")) || !trusted(path,S_IFDIR)) return false;
    DIR *dir=opendir(path);
    if (!dir) return false;
    /* libostree assigns n_deployments - deployment_index, highest is default. */
    struct dirent *e;
    unsigned best=0;
    while ((e=readdir(dir))) {
        unsigned i; int end=0;
        if (e->d_name[0]=='.') continue;
        if (sscanf(e->d_name,"ostree-%4u.conf%n",&i,&end)!=1 ||
            !end || e->d_name[end] || !i || i>9999) { best=0; break; }
        if (i>best) best=i;
    }
    closedir(dir);
    if (!best) return false;
    snprintf(path,sizeof path,STAGE "/boot/loader/entries/ostree-%u.conf",best);
    FILE *f=trusted(path,S_IFREG)?fopen(path,"re"):NULL;
    if (!f) return false;
    unsigned count=0;
    while (fgets(line,sizeof line,f)) {
        if (!strchr(line,'\n') && !feof(f)) {count=0;break;}
        if (strncmp(line,"options ",8)) continue;
        for (char *p=strtok(line+8," \t\n");p;p=strtok(NULL," \t\n"))
            if (!strncmp(p,"ostree=",7)) {
                count++;
                if (strlen(p)>=256) {count=2;break;}
                strcpy(arg,p);
            }
    }
    fclose(f);
    char boot[2],hash[65],serial[11]; int n=0;
    if (count!=1 || sscanf(arg,"ostree=/ostree/boot.%1[01]/armada/%64[0-9a-f]/%10[0-9]%n",
        boot,hash,serial,&n)!=3 || strlen(hash)!=64 || arg[n]) return false;
    snprintf(path,sizeof path,STAGE "%s",arg+7);
    if (!realpath(path,deploy) || strncmp(deploy,DEPLOY,strlen(DEPLOY))) return false;
    char *id=deploy+strlen(DEPLOY);
    n=0;
    if (sscanf(id,"%64[0-9a-f].%10[0-9]%n",hash,serial,&n)!=2 ||
        strlen(hash)!=64 || id[n] || !trusted(deploy,S_IFDIR) || !armada(deploy)) return false;
    snprintf(path,sizeof path,DEPLOY "%.76s/usr/lib/systemd/systemd",id);
    return trusted(path,S_IFREG) && !access(path,X_OK);
}
static int bind_dir(const char *from,const char *to)
{
    return mount(from,to,NULL,MS_BIND,NULL);
}
static int prepare_ota(void)
{
    char deploy[PATH_MAX],arg[256]={0},cmd[8192],usr[PATH_MAX];
    bool trial;
    if (!select_target(deploy,arg,&trial)) return 0;
    FILE *f=fopen("/proc/cmdline","re");
    if (!f) return 0;
    bool ok=fgets(cmd,sizeof cmd,f) && strchr(cmd,'\n') && !strstr(cmd,"ostree=");
    fclose(f);
    if (!ok || mkdir("/ota",0755) || mount("tmpfs","/ota","tmpfs",0,"mode=755")) return 0;
    const char *dirs[]={"usr","proc","dev","sys","sysroot","run","etc","etc/ostree"};
    for (size_t i=0;i<sizeof dirs/sizeof *dirs;i++) {
        char d[64];
        snprintf(d,sizeof d,"/ota/%s",dirs[i]);
        if (mkdir(d,0755)) goto fail;
    }
    snprintf(usr,sizeof usr,DEPLOY "%.76s/usr",deploy+strlen(DEPLOY));
    if (!trusted(usr,S_IFDIR) || bind_dir(usr,"/ota/usr") ||
        symlink("usr/lib","/ota/lib") || symlink("usr/lib64","/ota/lib64") ||
        bind_dir(STAGE,DST) || bind_dir("/dev","/ota/dev") || bind_dir("/sys","/ota/sys") ||
        mount("proc","/ota/proc","proc",MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL) ||
        mount("tmpfs","/ota/run","tmpfs",MS_NOSUID|MS_NODEV,"mode=755") ||
        mkdir("/ota/run/ostree",0755)) goto fail;
    int fd=creat("/ota/run/ostree/initramfs-mount-var",0600);
    if (fd<0) goto fail;
    close(fd);
    f=fopen("/ota/etc/ostree/prepare-root.conf","we");
    if (!f) goto fail;
    fputs("[composefs]\nenabled=no\n[sysroot]\nreadonly=true\n",f);
    if (fclose(f)) goto fail;
    cmd[strcspn(cmd,"\n")]=0;
    f=fopen("/ota/cmdline","we");
    if (!f) goto fail;
    fprintf(f,"%s %s\n",cmd,arg);
    if (fclose(f) || chmod("/ota/cmdline",0444) ||
        bind_dir("/ota/cmdline","/ota/proc/cmdline") ||
        mount(NULL,"/ota/proc/cmdline",NULL,MS_BIND|MS_REMOUNT|MS_RDONLY,NULL)) goto fail;
    /* The system generator prefers Android slot aliases over ostree=.
     * Refresh only this stateroot's active alias from the validated BLS entry. */
    if (strstr(cmd,"androidboot.")) {
        char *slot=strstr(cmd,"androidboot.slot_suffix=");
        const char *alias=STAGE "/ostree/root.a";
        if (slot) {
            slot+=strlen("androidboot.slot_suffix=");
            if (slot[0]!='_' || (slot[1]!='a' && slot[1]!='b') ||
                (slot[2] && slot[2]!=' ')) goto fail;
            if (slot[1]=='b') alias=STAGE "/ostree/root.b";
        }
        struct stat st;
        if (!lstat(alias,&st) && !S_ISLNK(st.st_mode)) goto fail;
        const char *tmp=STAGE "/ostree/.tb9707f-slot.new";
        if (unlink(tmp) && errno!=ENOENT) goto fail;
        if (symlink(deploy+strlen(STAGE "/ostree/"),tmp) || rename(tmp,alias)) goto fail;
    }
    pid_t pid=fork();
    if (!pid) {
        if (chroot("/ota") || chdir("/")) _exit(125);
#ifdef TEST_QEMU
        execl("/dev/qemu","qemu","/usr/lib/ostree/ostree-prepare-root","/sysroot",arg,NULL);
#else
        execl("/usr/lib/ostree/ostree-prepare-root","ostree-prepare-root","/sysroot",arg,NULL);
#endif
        _exit(126);
    }
    int status;
    struct stat init_st, systemd_st;
    if (pid<0 || waitpid(pid,&status,0)!=pid || status ||
        access("/ota/run/ostree-booted",F_OK) ||
        /* Allow normal generator runs and remount services after switch_root. */
        unlink("/ota/run/ostree/initramfs-mount-var") ||
        stat(DST "/sbin/init",&init_st) || stat(DST "/usr/lib/systemd/systemd",&systemd_st) ||
        init_st.st_ino!=systemd_st.st_ino || init_st.st_dev!=systemd_st.st_dev ||
        access(DST "/sbin/init",X_OK) ||
        !trusted(DST "/var/home",S_IFDIR) ||
        bind_dir("/newroot/var/home",DST "/var/home") ||
        mount("/ota/run",DST "/run",NULL,MS_MOVE,NULL) ||
        mount("/ota/proc",DST "/proc",NULL,MS_MOVE,NULL)) goto fail;
    if (trial) {
        if (rename(BASE "/activate",BASE "/trial-used")) goto fail;
        sync();
    }
    if (mount(DST,"/newroot",NULL,MS_MOVE,NULL)) goto fail;
    umount2("/ota",MNT_DETACH);
    rmdir("/ota");
    return 1;
fail:
    say("OSTree prepare failed errno=%ld, using legacy",errno,0);
    umount2("/ota",MNT_DETACH);
    rmdir("/ota");
    return 0;
}
