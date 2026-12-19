"""Run the production EC loop and replay formatting with simulated ports.

No actual interrupts, MWAIT, ACPI interpreter or timing are exercised.
Run with python3 tests/ec_replay.py on a host with clang++.
"""
from pathlib import Path
import subprocess
import tempfile

src = (Path(__file__).resolve().parents[1] / 'S0ixStandby/S0ixEcFilter.cpp').read_text()
def section(start, end):
    a = src.index(start)
    return src[a:src.index(end, a)]

code = r'''
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
using namespace std;
uint32_t gIgnore[8];
''' + section('uint32_t gSleeps', 'inline uint64_t') + r'''
uint32_t apic[5]={0,0,0,0,73}, *gIoapic=apic;
int gEcCmd=1,gEcData=2,sciGsi=9;
bool gReady=true,ecFilter=true;
uint32_t ecGpe=110,gpe0Half=16,gpe0StsPort=32,gpe0EnPort=48,pm1StsPort=7;
uint32_t status,enabled,pm1,clears,reads;
constexpr unsigned EC=1u<<14,OTHER=1u<<15;
vector<unsigned> pending;
bool busy,timeout,awaitingResponse,slow;
unsigned delays,remaining;
void IODelay(unsigned us){
    assert(us==10);delays++;
    if(remaining)remaining--;
}
unsigned inw(int){return pm1;}
unsigned inl(int port){return port==44?status:port==60?enabled:0;}
void outl(int port,unsigned value){assert(port==44 && value==EC);clears++;}
unsigned inb(int port){
    if(port==1){
        unsigned status=pending.empty()?0:0x20;
        if(awaitingResponse)return status | ((timeout || remaining)?0:1);
        return status | ((busy || remaining)?2:0);
    }
    assert(awaitingResponse);
    awaitingResponse=false;
    remaining=slow?1999:0;
    assert(port==2 && !pending.empty());
    auto q=pending.front();pending.erase(pending.begin());return q;
}
''' + section('constexpr unsigned kWaitPolls','bool swallow') + r'''
void outb(int port,int value){assert(port==1 && value==0x84 && !awaitingResponse);
    awaitingResponse=true;remaining=slow?1999:0;reads++;}
bool irrHas(int,bool &others){others=true;return false;}
''' + section('const char *const kExit','} // namespace') + '''
void run()
''' + section('{\n\tgLoops = 0;', '\t\tif (pend)') + r'''
        assert(false);
    }
}
constexpr int kIOReturnSuccess=0;
#define LOG(...) ((void)0)
struct Report {
    string result;
    void setProperty(const char *key,const char *value){result=value;}
} report,*me=&report;
struct Device {
    string methods;
    int evaluateObject(const char *q){methods+=q;return strcmp(q,"_Q11")==0?-1:0;}
} device, *gEcDev=&device;
string replay(){
    unsigned long sec=0;
''' + section('uint8_t q[kQueryLimit];', 'clock_sec_t sec;') + section('char h[sizeof(gHist[0])];','snprintf(gHist') + r'''
    return h;
}
int main(int argc,char **argv){
    int id=atoi(argv[1]);
    gIgnore[0]=1u<<17;
    status=enabled=EC;
    pending={0x38,0x11,0x39,0x38};
    switch(id){
    case 0: enabled=0;break;
    case 1: status=enabled=EC|OTHER;break;
    case 2: pm1=256;break;
    case 3: status=0;break;
    case 4: busy=true;break;
    case 5: timeout=true;break;
    case 6: pending.assign(33,17);break;
    case 7: gOrderN=32;break;
    case 8: pending={17};break;
    case 9: pending.clear();break;
    case 10: break;
    case 11: ecFilter=false;break;
    case 12: enabled=0;pending.assign(8,17);pending.push_back(0x38);break;
    case 13: enabled=0;pending.assign(31,17);pending.push_back(0x38);break;
    case 14: enabled=0;pending.assign(32,17);pending.push_back(0x38);break;
    case 15: pending.assign(32,17);break;
    case 16: pending.assign(8,17);pending.push_back(0x38);break;
    case 18: slow=true;remaining=1999;pending.assign(32,17);break;
    case 19: enabled=0;timeout=true;break;
    case 17: pending.clear();for(unsigned i=1;i<=32;i++)pending.push_back(i);break;
    }
    run();
    if(id==18){
        assert(!clears && gExit==10 && reads==8 && delays==31984);
        assert(!awaitingResponse && pending.size()==24);
    }else if(id==19){
        assert(!clears && gExit==3 && reads==1 && delays==2000);
        replay();assert(report.result.find("drain incomplete")!=string::npos);
    }else if(id==12 || id==13 || id==16){
        assert(!clears && pending.empty() && reads==(id==13?32:9));
        assert(gExit==(id==16?4:3));
        assert(replay().find("[38]")!=string::npos && device.methods=="_Q11_Q38");
    }else if(id==14){
        assert(!clears && reads==32 && pending.size()==1 && pending.front()==0x38);
        assert(gExit==3);
        replay();assert(report.result.find("drain incomplete")!=string::npos);
    }else if(id==15){
        assert(clears==1 && reads==32 && pending.empty() && gQIgnored==32);
    }else if(id==17){
        assert(!clears && gOrderN==32 && replay().find("[20]")!=string::npos);
        assert(device.methods.size()==32*4);
    }else if(id<=3 || id==10){
        assert(!clears && reads==4 && gOrderN==3);
        assert(gExit==(id==10?4:id==2?1:id==1?2:3));
        assert(replay().find("queries: [38] 11 [39] [38]")!=string::npos);
        assert(device.methods=="_Q38_Q11_Q39");
        assert(report.result=="#1: 3 methods, 1 failed");
    }else if(id<=7){
        assert(!clears && gExit==10 && !pending.empty());
        assert(reads==(id==6?32:id==5?1:0));
    }else if(id==11){
        assert(!reads && !clears);
    }else{
        assert(clears==1 && gExit==5 && gEmpty==(id==9));
        assert(gQIgnored==(id==8));
        if(id==9){replay();assert(report.result=="#1: 0 methods, 0 failed");}
    }
}
'''
with tempfile.TemporaryDirectory() as tmp:
    binary = Path(tmp) / 'ec'
    subprocess.run(['clang++', '-std=c++17', '-x', 'c++', '-', '-o', binary],
                   input=code, text=True, check=True)
    for case in range(20):
        subprocess.run([binary, str(case)], check=True)
