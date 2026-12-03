// The web core's public API (ARCHITECTURE.md §2–3), ported from ViewerCore with the same names.
// Swift overloads become distinct names: Camera.zoom(notches:) → zoomNotches, (pinchScale:) → zoomPinch.
export { CameraConstants } from "./CameraConstants.ts";
export { Angle, Viewpoint, ViewpointError, ViewSize, type ViewpointInvalid } from "./Viewpoint.ts";
export { GPano, Panorama, Photo, PhotoInfo, PhotoInfoError, Projection, type PhotoFile } from "./Photo.ts";
export { AngularVelocity, Camera, Inertia } from "./Camera.ts";
export { DragTracker } from "./DragTracker.ts";
export { KeyDirection, KeyZoom, type ArrowKey } from "./Keyboard.ts";
export {
  Viewer,
  type LoadRequest,
  type ViewerContent,
  type ViewerIntent,
  type ViewerState,
} from "./Viewer.ts";
export {
  Result,
  type DecodedPhoto,
  type PanoramaRenderer,
  type PhotoDecodeError,
  type PhotoDecoder,
} from "./Ports.ts";
