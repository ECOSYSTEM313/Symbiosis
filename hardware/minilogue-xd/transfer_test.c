// Offline packet and slot guards. No CoreMIDI client is created.
#define XD_TRANSFER_TEST
#include "transfer.c"
#include <assert.h>
int main(void) {
    char path[]="/tmp/xd-transfer-test.XXXXXX";
    int tmp=mkstemp(path);
    assert(tmp>=0);
    close(tmp);
    int lock=exclusive(path);
    assert(lock>=0 && exclusive(path)<0);
    close(lock);
    lock=exclusive(path);
    assert(lock>=0);
    close(lock);
    assert(unlink(path)==0);

    Report r={.in=-1,.out=-1,.bridge=-1,.installed=-1};
    record(&r,"    in  3: minilogue xd KBD/KNOB");
    record(&r,"    out 2: minilogue xd MIDI OUT");
    assert(r.in==3 && r.out==-1);
    record(&r,"    out 3: minilogue xd SOUND");
    assert(!validPorts(&r));
    strcpy(local,"Symbiosis xd transfer 22");
    record(&r,"    out 5: Symbiosis xd transfer 22");
    Report current=r;
    assert(samePorts(&r,&current));
    current.in=4;
    assert(!samePorts(&r,&current));
    current=r; current.bridge=6;
    assert(!samePorts(&r,&current));
    current=r; current.out=4;
    assert(!samePorts(&r,&current));
    current=r; current.out=current.bridge;
    assert(!validPorts(&current));
    current=r;
    record(&current,"    in 7: KORG minilogue xd KBD/KNOB 2");
    assert(!validPorts(&current));
    current=r;
    record(&current,"    out 7: minilogue xd SOUND 2");
    assert(!validPorts(&current));
    record(&r,"[0]: \"waves\" v1.00-0 api:1.00-0");
    record(&r,"[1]: free.");
    record(&r,"[2]: \"Tide Pool\" v1.00-0 api:1.01-0");
    assert(r.out==3 && r.free==2 && r.installed==2 && r.count==3);
    record(&r,"    out 4: minilogue xd SOUND");
    assert(r.out==-2);
    uint8_t load[100]={0xf0,0x42,0x30,0,1,0x51,0x4a,4,1,[99]=0xf7};
    uint8_t api[]={0xf0,0x42,0x31,0,1,0x51,0x17,0xf7};
    assert(!route(load,sizeof(load),1));
    assert(route(api,sizeof(api),-1));
    assert(route(api,sizeof(api),1));
    uint8_t request[]={0xf0,0x42,0x31,0,1,0x51,0x18,4,0xf7};
    assert(route(request,sizeof(request),-1));
    request[7]=0x90;
    assert(!route(request,sizeof(request),-1));
    for (int i=0x80;i<=0xff;i++) {
        load[14]=(uint8_t)i;
        assert(!route(load,sizeof(load),1));
        assert(!atomic_load(&sent));
    }
    load[14]=0;
    assert(!route(load,sizeof(load),-1));
    assert(!route(load,sizeof(load),2));
    load[7]=3;
    assert(!route(load,sizeof(load),1));
    load[7]=4;
    load[6]=0x40;
    assert(!route(load,sizeof(load),1));
    load[6]=0x4a;
    uint8_t expected[sizeof load];memcpy(expected,load,sizeof load);expected[2]=0x31;
    assert(route(load,sizeof(load),1));
    assert(!memcmp(expected,load,sizeof load));
    assert(!route(load,sizeof(load),1));
    atomic_store(&sent,0);
    api[2]=0x33;
    assert(!route(api,sizeof(api),1));
    assert(atomic_load(&address)==0x31 && atomic_load(&invalidated));
    assert(!route(load,sizeof(load),1));
    assert(!atomic_load(&sent));
    puts("xd transfer tests passed");
}
