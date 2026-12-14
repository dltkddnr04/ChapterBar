#ifndef CB_TRANSPORT_BENCHMARK_H
#define CB_TRANSPORT_BENCHMARK_H
#import <Foundation/Foundation.h>
// Run only on the Lab's serial Safari queue. The callback is checked between
// requests so cancellation cannot replay a side effect.
NSString *CBRunTransportBenchmark(NSString *stateJS,NSString *scrubJS,NSString *pageJS,NSString *videoID,NSString *documentToken,NSString *knownHeat,BOOL (^shouldContinue)(void),void (^progress)(NSString *));
#endif
