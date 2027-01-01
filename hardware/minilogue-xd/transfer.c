// Symbiosis • macOS bridge for the Korg minilogue xd and logue-cli 0.07-2b.
// Korg's probe uses the discovered global MIDI channel. Its load command
// sends 0x30 even on a channel-2 xd. Only the address in that frame changes.
// No direct writes to the synth's global settings, programs, or occupied slots.
#include <CoreMIDI/CoreMIDI.h>
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <spawn.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
enum { slots = 16, limit = 49152 };
typedef struct {
    int in, out, bridge, count, installed;
    unsigned free;
    int xd;
    char list[slots][160];
} Report;

static const char *knobs = "minilogue xd KBD/KNOB";
static const char *synth = "minilogue xd SOUND";
static char local[96];
static char expectedName[16]="\"Tide Pool\"";
static atomic_uchar address;
static atomic_int sent, invalidated;

// Hold one advisory lock across both scans and the load. Leave the inode in
// place so a second launch cannot acquire another lock on the same path.
static int exclusive(const char *path) {
    int fd=open(path,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);
    if (fd<0) return -1;
    struct stat st;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_uid!=getuid() ||
        flock(fd,LOCK_EX|LOCK_NB)) {
        close(fd);
        return -1;
    }
    return fd;
}

static int matches(const char *name, const char *expected) {
    if (!strncasecmp(name,"KORG ",5)) name += 5;
    return !strcasecmp(name,expected);
}

// CoreMIDI may add a number to the second instance of an identical device.
static int numbered(const char *name, const char *expected) {
    if (!strncasecmp(name,"KORG ",5)) name += 5;
    size_t n=strlen(expected);
    if (strncasecmp(name,expected,n) || name[n]!=' ' || !name[n+1]) return 0;
    for (name+=n+1; *name; ++name) if (*name<'0' || *name>'9') return 0;
    return 1;
}

static void record(Report *r, const char *line) {
    char name[256]; int index;
    if (sscanf(line," in %d: %255[^\r\n]",&index,name)==2) {
        if (numbered(name,knobs)) r->in=-2;
        if (matches(name,knobs)) r->in = r->in == -1 ? index : -2;
    }
    if (sscanf(line," out %d: %255[^\r\n]",&index,name)==2) {
        if (numbered(name,synth)) r->out=-2;
        if (matches(name,synth)) r->out = r->out == -1 ? index : -2;
        if (local[0] && strstr(name,local)) r->bridge = r->bridge == -1 ? index : -2;
    }
    if (strstr(line,"> Device: minilogue xd")) r->xd = 1;
    if (sscanf(line," [%d]: %159[^\r\n]",&index,name)==2 && index>=0 && index<slots) {
        ++r->count;
        strcpy(r->list[index],name);
        if (!strcmp(name,"free.")) r->free |= 1u<<index;
        if (!strncmp(name,expectedName,strlen(expectedName))) r->installed = index;
    }
}

static int validPorts(const Report *a) {
    return a->in>=0 && a->out>=0 && a->bridge>=0 && a->out!=a->bridge;
}

static int samePorts(const Report *a, const Report *b) {
    return validPorts(a) && validPorts(b) &&
           a->in==b->in && a->out==b->out && a->bridge==b->bridge;
}

#ifndef XD_TRANSFER_TEST
static MIDIEndpointRef target, source;
static MIDIPortRef tx;
static unsigned char packet[limit];
static size_t used;
static atomic_int allowed = -1;
static atomic_uint bridgeID;

static void changed(const MIDINotification *msg,void *ctx) {
    (void)ctx;
    if (msg->messageID!=kMIDIMsgObjectAdded && msg->messageID!=kMIDIMsgObjectRemoved) return;
    const MIDIObjectAddRemoveNotification *e=(const MIDIObjectAddRemoveNotification *)msg;
    if (e->childType!=kMIDIObjectType_Source && e->childType!=kMIDIObjectType_Destination) return;
    unsigned bridge=atomic_load(&bridgeID);
    if (!bridge || (msg->messageID==kMIDIMsgObjectAdded && e->child==bridge)) return;
    atomic_store(&invalidated,1);
}

// Run the selected local Korg tool without a shell. Parse its own list rather
// than assuming CoreMIDI and logue-cli enumerate their ports in the same order.
static int run(Report *r, char *const args[]) {
    int fd[2], status;
    if (pipe(fd)) return 0;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addclose(&actions,fd[0]);
    posix_spawn_file_actions_adddup2(&actions,fd[1],STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions,fd[1],STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions,fd[1]);
    pid_t pid;
    int error = posix_spawn(&pid,args[0],&actions,NULL,args,environ);
    posix_spawn_file_actions_destroy(&actions);
    close(fd[1]);
    if (error) {close(fd[0]); return 0;}
    FILE *f = fdopen(fd[0],"r");
    char line[768];
    if (f) {
        while (fgets(line,sizeof(line),f)) {
            record(r,line);
            if (strcmp(args[1],"probe") || strcmp(args[2],"-l")) fputs(line,stdout);
        }
        fclose(f);
    } else close(fd[0]);
    while (waitpid(pid,&status,0)<0) if (errno!=EINTR) return 0;
    return WIFEXITED(status) && WEXITSTATUS(status)==0;
}

static MIDIEndpointRef endpoint(int input) {
    MIDIEndpointRef found=0;
    ItemCount count=input ? MIDIGetNumberOfSources() : MIDIGetNumberOfDestinations();
    const char *expected=input ? knobs : synth;
    for (ItemCount i=0;i<count;i++) {
        MIDIEndpointRef e=input ? MIDIGetSource(i) : MIDIGetDestination(i);
        CFStringRef label=NULL;
        char name[256];
        if (MIDIObjectGetStringProperty(e,kMIDIPropertyDisplayName,&label) || !label) continue;
        int ok=CFStringGetCString(label,name,sizeof(name),kCFStringEncodingUTF8);
        CFRelease(label);
        if (!ok) continue;
        if (numbered(name,expected)) return 0;
        if (!matches(name,expected)) continue;
        if (found) return 0;
        found=e;
    }
    return found;
}
#endif

// Only the exact device inquiry, status requests, and one oscillator load
// addressed to the independently verified first free slot may pass.
static int route(uint8_t *p, size_t n, int freeSlot) {
    if (atomic_load(&invalidated)) return 0;
    static const uint8_t inquiry[]={0xf0,0x42,0x50,0,0x55,0xf7};
    if (n==sizeof(inquiry) && !memcmp(p,inquiry,n)) return 1;
    if (n<8 || p[0]!=0xf0 || p[1]!=0x42 || (p[2]&0xf0)!=0x30 ||
        p[3]!=0 || p[4]!=1 || p[5]!=0x51 || p[n-1]!=0xf7) return 0;
    for (size_t i=1;i<n-1;i++) if (p[i]&0x80) return 0;
    uint8_t addr=atomic_load(&address);
    if (p[6]==0x17 && n==8) {
        // Pin the first probe's channel until verification has finished.
        if (!addr && freeSlot<0 && atomic_compare_exchange_strong(&address,&addr,p[2])) return 1;
        if (addr && addr==p[2]) return 1;
        atomic_store(&invalidated,1);
        return 0;
    }
    if (!addr) return 0;
    if ((p[6]==0x18 && n==9) || (p[6]==0x19 && n==10)) return p[2]==addr;
    if (p[6]!=0x4a || n<64 || p[7]!=4 || freeSlot<0 || freeSlot>=slots || p[8]!=freeSlot ||
        (p[2]!=0x30 && p[2]!=addr)) return 0;
    if (atomic_exchange(&sent,1)) return 0;
    p[2]=addr;
    return 1;
}

#ifndef XD_TRANSFER_TEST
static void receive(const MIDIPacketList *list,void *ctx,void *src) {
    (void)ctx; (void)src;
    const MIDIPacket *m=&list->packet[0];
    for (UInt32 i=0;i<list->numPackets;i++,m=MIDIPacketNext(m)) {
        for (UInt16 j=0;j<m->length;j++) {
            uint8_t b=m->data[j];
            if (b>=0xf8) continue;
            if (b==0xf0) used=0;
            if ((!used && b!=0xf0) || used==limit) { used=0; continue; }
            packet[used++]=b;
            if (b!=0xf7) continue;
            int slot=atomic_load(&allowed);
            if (route(packet,used,slot)) {
                static union { MIDIPacketList list; uint8_t raw[limit+64]; } out;
                MIDIPacketList *l=&out.list;
                if (!MIDIPacketListAdd(l,sizeof(out),MIDIPacketListInit(l),0,used,packet) ||
                    MIDISend(tx,target,l)) atomic_store(&invalidated,1);
            }
            used=0;
        }
    }
}

static int ports(char *tool, Report *r) {
    *r=(Report){.in=-1,.out=-1,.bridge=-1,.installed=-1};
    return run(r,(char *[]){tool,"probe","-l",NULL}) && validPorts(r) &&
           endpoint(1)==source && endpoint(0)==target && !atomic_load(&invalidated);
}

static int scan(char *tool, Report *r) {
    if (!ports(tool,r)) return 0;
    char a[16],b[16];
    snprintf(a,sizeof(a),"%d",r->in);
    snprintf(b,sizeof(b),"%d",r->bridge);
    Report snapshot={.installed=-1};
    if (!run(&snapshot,(char *[]){tool,"probe","-i",a,"-o",b,"-m","osc",NULL}) ||
        !snapshot.xd || snapshot.count!=slots || !atomic_load(&address) || atomic_load(&invalidated)) return 0;
    for (int i=0;i<slots;i++) if (!snapshot.list[i][0]) return 0;
    snapshot.in=r->in;
    snapshot.out=r->out;
    snapshot.bridge=r->bridge;
    *r=snapshot;
    return 1;
}

int main(int argc,char **argv) {
    if (argc!=3 && argc!=4) return 2;
    char *tool=argv[1];
    if (strcmp(argv[2],"--probe") && strcmp(argv[2],"--load")) return 2;
    int load=!strcmp(argv[2],"--load");
    if (argc!=3+load || tool[0]!='/' || (load && argv[3][0]!='/')) return 2;
    if (load) {
        const char *unit = strrchr(argv[3],'/')+1;
        const char *ext = strrchr(unit,'.');
        if (!ext || strcmp(ext,".mnlgxdunit") || ext==unit || ext-unit>12) return 2;
        if (strcmp(unit,"Symbiosis.mnlgxdunit"))
            snprintf(expectedName,sizeof(expectedName),"\"%.*s\"",(int)(ext-unit),unit);
        Report check={0};
        if (!run(&check,(char *[]){tool,"check","-u",argv[3],NULL})) return 2;
    }
    char tmp[PATH_MAX],lockpath[PATH_MAX];
    size_t len=confstr(_CS_DARWIN_USER_TEMP_DIR,tmp,sizeof(tmp));
    if (!len || len>sizeof(tmp) ||
        snprintf(lockpath,sizeof(lockpath),"%s/symbiosis-xd-transfer.lock",tmp)>=(int)sizeof(lockpath)) return 3;
    int lock=exclusive(lockpath);
    if (lock<0) {fputs("Cannot acquire the minilogue xd transfer lock.\n",stderr);return 3;}
    setvbuf(stdout,NULL,_IOLBF,0);
    MIDIClientRef client;
    MIDIEndpointRef bridge;
    snprintf(local,sizeof(local),"Symbiosis xd transfer %d",getpid());
    CFStringRef title=CFStringCreateWithCString(NULL,local,kCFStringEncodingUTF8);
    if (MIDIClientCreate(CFSTR("Symbiosis oscillator transfer"),changed,NULL,&client) ||
        MIDIOutputPortCreate(client,title,&tx) || !(target=endpoint(0)) || !(source=endpoint(1)) ||
        MIDIDestinationCreate(client,title,receive,NULL,&bridge)) return 3;
    atomic_store(&bridgeID,bridge);
    CFRelease(title);
    int result=3;
    Report before,after;
    if (!scan(tool,&before)) goto done;
    if (!load) {result=0;goto done;}
    if (before.installed >= 0) { result=4; goto done; }
    if (!before.free) {result=5;goto done;}
    int first=__builtin_ctz(before.free);
    // logue-cli gets fresh port indexes in each process. Re-list directly
    // before load and stop if the device or the virtual destination moved.
    Report now;
    if (!ports(tool,&now) || !samePorts(&before,&now)) goto done;
    char a[16],b[16];
    snprintf(a,sizeof(a),"%d",now.in);
    snprintf(b,sizeof(b),"%d",now.bridge);
    atomic_store(&allowed,first);
    Report reply={0};
    run(&reply,(char *[]){tool,"load","-i",a,"-o",b,"-u",argv[3],NULL});
    atomic_store(&allowed,-1);
    // A CLI timeout cannot tell us whether the unit was installed.
    result=6;
    if (!atomic_load(&sent) || !scan(tool,&after) || !samePorts(&before,&after) ||
        after.installed!=first) goto done;
    for (int i=0;i<slots;i++) if (i!=first && strcmp(before.list[i],after.list[i])) goto done;
    printf("%s verified in USER %d. All other slots unchanged.\n",expectedName,first+1);
    result=0;
done:
    MIDIClientDispose(client);
    close(lock);
    return result;
}
#endif
