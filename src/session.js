// A bridge owner is one native process, not a protocol version or a tab.
// Invoked before installing the reader and command functions. Repeated polls
// from the same process must never interrupt an active gesture.
((owner) => {
  if(typeof owner!=='string'||!owner)return false;
  if(window.__chapterBarOwner===owner)return true;
  const native=window.__chapterBarNativeScrubV1;
  const browser=window.__chapterBarBrowserScrubV1;
  const browserOwned=!!browser?.active;
  // Dispose listeners before releasing synthetic events. Never let an old
  // native cancellation compete with a genuine browser-owned gesture.
  if(browser){browser.dispose?.();delete window.__chapterBarBrowserScrubV1;}
  if(native){
    if(native.version===2)native.release?.(browserOwned?false:'cancel');
    else {
      // Legacy pre-v2 sessions use a boolean release and lack initialTime.
      // Do not commit an abandoned preview on migration.
      native.release?.(false);
    }
    delete window.__chapterBarNativeScrubV1;
  }
  const revision=window.__chapterBarPresentationV1;
  // Old releases did not expose a listener disposer. Keep their passive
  // revision counter rather than orphan its listeners and register duplicates.
  // New releases have a disposer and can recreate their counter cleanly.
  if(revision?.dispose){revision.dispose();delete window.__chapterBarPresentationV1;}
  for(const key of [
    '__chapterBarStateReaderV5','__chapterBarCommandV3','__chapterBarCombinedV3',
    '__chapterBarPlaybackV2','__chapterBarCommandEvidence','__chapterBarStateSnapshot',
    '__chapterBarMetadataV4','__touchBarVideoSession','__touchBarVerifiedChapters',
    '__touchBarChapterLabels','__chapterBarHeatCheckedAt','__chapterBarProtocol'
  ])delete window[key];
  // Keep only the passive, calibrated heat raster across a native restart.
  // The new reader revalidates video identity, duration and chapter geometry.
  window.__chapterBarLiveEnabled=false;
  // The document token describes the page, not the native process.
  // Preserve it so a guarded route cannot accidentally target another tab.
  window.__chapterBarOwner=owner;
  return true;
})
