#import "XSMetrics.h"

#import <mach/mach.h>
#import <os/lock.h>

enum { kWindow = 120 };   // the mean and maximum over the last 120 samples (2 s of frames)

typedef struct {
    double samples[kWindow];
    NSUInteger next, count;
} Ring;

static Ring sRings[XSMetricCount];
static NSUInteger sDropped;
static os_unfair_lock sLock = OS_UNFAIR_LOCK_INIT;   // tiles record from their queue

static os_log_t Log(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("tools.robs.xournalstudio", "Editor"); });
    return log;
}

// The SDK's signpost macros carry an attribute only Apple's clang knows.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunknown-attributes"
XSInterval XSIntervalBegin(XSMetric metric) {
    XSInterval i = {metric, os_signpost_id_generate(Log()), CACurrentMediaTime()};
    switch (metric) {
        case XSMetricStrokeDraw: os_signpost_interval_begin(Log(), i.sign, "LiveStroke"); break;
        case XSMetricTile: os_signpost_interval_begin(Log(), i.sign, "Tile"); break;
        case XSMetricCommit: os_signpost_interval_begin(Log(), i.sign, "Commit"); break;
        case XSMetricErase: os_signpost_interval_begin(Log(), i.sign, "Erase"); break;
        default: break;
    }
    return i;
}

void XSIntervalEnd(XSInterval i) {
    switch (i.metric) {
        case XSMetricStrokeDraw: os_signpost_interval_end(Log(), i.sign, "LiveStroke"); break;
        case XSMetricTile: os_signpost_interval_end(Log(), i.sign, "Tile"); break;
        case XSMetricCommit: os_signpost_interval_end(Log(), i.sign, "Commit"); break;
        case XSMetricErase: os_signpost_interval_end(Log(), i.sign, "Erase"); break;
        default: break;
    }
    XSMetricsRecord(i.metric, XSMillis(i.start, CACurrentMediaTime()));
}
#pragma clang diagnostic pop

void XSMetricsRecord(XSMetric metric, double milliseconds) {
    os_unfair_lock_lock(&sLock);
    Ring *r = &sRings[metric];
    r->samples[r->next] = milliseconds;
    r->next = (r->next + 1) % kWindow;
    if (r->count < kWindow) r->count++;
    if (metric == XSMetricFrameInterval && milliseconds > 1.5 * 1000.0 / 60) sDropped++;
    os_unfair_lock_unlock(&sLock);
}

XSMetricsValue XSMetricsGet(XSMetric metric) {
    os_unfair_lock_lock(&sLock);
    Ring r = sRings[metric];
    os_unfair_lock_unlock(&sLock);
    XSMetricsValue v = {0, 0, 0, r.count};
    if (r.count == 0) return v;
    double sum = 0;
    for (NSUInteger i = 0; i < r.count; i++) {
        sum += r.samples[i];
        v.max = MAX(v.max, r.samples[i]);
    }
    v.mean = sum / (double)r.count;
    v.last = r.samples[(r.next + kWindow - 1) % kWindow];
    return v;
}

NSUInteger XSMetricsDroppedFrames(void) { return sDropped; }

void XSMetricsReset(void) {
    os_unfair_lock_lock(&sLock);
    memset(sRings, 0, sizeof sRings);
    sDropped = 0;
    os_unfair_lock_unlock(&sLock);
}

uint64_t XSMetricsFootprint(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint;
}
