#define _GNU_SOURCE
#include <linux/uinput.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <glob.h>
#include <poll.h>
#include <signal.h>
#include <errno.h>
#include <time.h>
#define CHECK(x) do{if((x)<0){perror(#x);exit(1);}}while(0)
static int motor[2]={-1,-1},mid[2]={-1,-1},u;
static volatile sig_atomic_t quit;
static void stop(int n){quit=1;}
static void send_ev(int fd,int type,int code,int value){
 struct input_event e={.type=type,.code=code,.value=value};
 if(write(fd,&e,sizeof e)!=sizeof e)perror("event");
}
static void motors(void){
 glob_t gl={0};glob("/sys/class/input/event*/device",0,NULL,&gl);
 for(int i=0;i<gl.gl_pathc;i++){
 char *p=realpath(gl.gl_pathv[i],NULL),dev[64],name[128]={0};int n;
 if(!p)continue;
 int j=strstr(p,"/16-005a/")?0:strstr(p,"/17-005b/")?1:-1; free(p);
 if(j<0||sscanf(gl.gl_pathv[i],"/sys/class/input/event%d",&n)!=1)continue;
 snprintf(dev,sizeof dev,"/dev/input/event%d",n);
 int fd=open(dev,O_RDWR|O_CLOEXEC);
 if(fd>=0&&ioctl(fd,EVIOCGNAME(sizeof name),name)>0&&!strcmp(name,"awinic_haptic")){
 motor[j]=fd;fprintf(stderr,"motor %d %s\n",j,dev);
 }else if(fd>=0)close(fd);
 }globfree(&gl);
}
static void drive(int j,int mag,int ms){
 int fd=motor[j];if(fd<0)return;
 if(mid[j]>=0)send_ev(fd,EV_FF,mid[j],0);
 if(!mag)return;
 struct ff_effect e={.type=FF_RUMBLE,.id=mid[j],.replay.length=ms};
 e.u.rumble.strong_magnitude=mag>30000?30000:mag;
 if(ioctl(fd,EVIOCSFF,&e)<0){perror("motor upload");return;}
 mid[j]=e.id;send_ev(fd,EV_FF,e.id,1);
}
static void cleanup(void){
 for(int j=0;j<2;j++)if(mid[j]>=0){drive(j,0,0);ioctl(motor[j],EVIOCRMFF,mid[j]);}
}
#define N 16
static struct ff_effect fx[N];
static int playing=-1;
static long now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1000+t.tv_nsec/1000000;}
static long deadline;
static void play(int id){
 playing=id;
 if(id<0){drive(0,0,0);drive(1,0,0);return;}
 struct ff_effect *e=&fx[id];int ms=e->replay.length;
 if(!ms||ms>1500)ms=1500;
 deadline=now()+ms;
 fprintf(stderr,"FF %d %u %u %dms\n",id,e->u.rumble.strong_magnitude,e->u.rumble.weak_magnitude,ms);
 drive(0,e->u.rumble.strong_magnitude,ms);drive(1,e->u.rumble.weak_magnitude,ms);
}
static void output(struct input_event e){
 if(e.type==EV_UINPUT&&e.code==UI_FF_UPLOAD){
 struct uinput_ff_upload a={.request_id=e.value};CHECK(ioctl(u,UI_BEGIN_FF_UPLOAD,&a));
 int k=a.effect.id;a.retval=-EINVAL;
 if(k>=0&&k<N&&a.effect.type==FF_RUMBLE){fx[k]=a.effect;a.retval=0;if(k==playing)play(k);}
 CHECK(ioctl(u,UI_END_FF_UPLOAD,&a));
 }else if(e.type==EV_UINPUT&&e.code==UI_FF_ERASE){
 struct uinput_ff_erase a={.request_id=e.value};CHECK(ioctl(u,UI_BEGIN_FF_ERASE,&a));
 if(a.effect_id<N){if(playing==a.effect_id)play(-1);fx[a.effect_id].type=0;}
 a.retval=0;CHECK(ioctl(u,UI_END_FF_ERASE,&a));
 }else if(e.type==EV_FF&&e.code<N&&fx[e.code].type){
 if(e.value)play(e.code);else if(playing==e.code)play(-1);
 }
}
static int axes[]={0,1,3,4,2,5,16,17},raw[]={0,1,2,5,10,9,16,17};
static int keys[]={304,305,0,307,308,0,310,311,0,0,314,315,316,317,318,0};
static void sync_state(int fd){
 unsigned long bits[16]={0};CHECK(ioctl(fd,EVIOCGKEY(sizeof bits),bits));
 for(int i=0;i<16;i++)if(keys[i])send_ev(u,EV_KEY,keys[i],(bits[(304+i)/64]>>((304+i)%64))&1);
 for(int i=0;i<8;i++){struct input_absinfo a;CHECK(ioctl(fd,EVIOCGABS(raw[i]),&a));send_ev(u,EV_ABS,axes[i],a.value);}
 send_ev(u,EV_SYN,0,0);
}
int main(int argc,char **argv){
 if(argc!=2)return 2;
 int fd=open(argv[1],O_RDWR|O_CLOEXEC);CHECK(fd);
 char name[128]={0};CHECK(ioctl(fd,EVIOCGNAME(sizeof name),name));
 struct input_id id;CHECK(ioctl(fd,EVIOCGID,&id));
 if(id.vendor!=0x3537||id.product!=0x1154||strcmp(name,"Legion Gaming Controller-G3"))return 2;
 CHECK(ioctl(fd,EVIOCGRAB,1));motors();atexit(cleanup);
 signal(SIGTERM,stop);signal(SIGINT,stop);
 u=open("/dev/uinput",O_RDWR|O_NONBLOCK);CHECK(u);
 CHECK(ioctl(u,UI_SET_EVBIT,EV_KEY));CHECK(ioctl(u,UI_SET_EVBIT,EV_ABS));
 CHECK(ioctl(u,UI_SET_EVBIT,EV_FF));CHECK(ioctl(u,UI_SET_FFBIT,FF_RUMBLE));
 for(int i=0;i<16;i++)if(keys[i])CHECK(ioctl(u,UI_SET_KEYBIT,keys[i]));
 for(int i=0;i<8;i++){
 struct uinput_abs_setup a={.code=axes[i]};CHECK(ioctl(fd,EVIOCGABS(raw[i]),&a.absinfo));
 CHECK(ioctl(u,UI_SET_ABSBIT,axes[i]));CHECK(ioctl(u,UI_ABS_SETUP,&a));}
 struct uinput_setup s={.id={BUS_BLUETOOTH,0x3537,0x9707,1},.name="TB9707F G3 Bridge",.ff_effects_max=N};
 CHECK(ioctl(u,UI_DEV_SETUP,&s));CHECK(ioctl(u,UI_DEV_CREATE));sync_state(fd);
 struct pollfd p[]={{fd,POLLIN},{u,POLLIN}};int dropped=0;
 while(!quit){
 int r=poll(p,2,playing<0?300:10);if(r<0&&errno==EINTR)continue;CHECK(r);
 if(playing>=0&&now()>=deadline)play(-1);
 if((p[0].revents|p[1].revents)&(POLLHUP|POLLERR))break;
 struct input_event e;
 if(p[1].revents&POLLIN&&read(u,&e,sizeof e)==sizeof e)output(e);
 if(!(p[0].revents&POLLIN))continue;
 if(read(fd,&e,sizeof e)!=sizeof e)break;
 if(e.type==EV_SYN&&e.code==SYN_DROPPED)dropped=1;
 if(dropped){if(e.type==EV_SYN&&e.code==0){sync_state(fd);dropped=0;}continue;}
 if(e.type==EV_SYN)send_ev(u,e.type,e.code,e.value);
 if(e.type==EV_KEY&&e.code>=304&&e.code<320&&keys[e.code-304])send_ev(u,EV_KEY,keys[e.code-304],e.value);
 if(e.type==EV_ABS)for(int i=0;i<8;i++)if(e.code==raw[i])send_ev(u,EV_ABS,axes[i],e.value);
 }
 ioctl(u,UI_DEV_DESTROY);return 0;
}
