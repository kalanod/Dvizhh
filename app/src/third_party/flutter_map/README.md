# Flutter Map 8.3.2

This directory contains the runtime sources and assets from [flutter_map 8.3.2](https://pub.dev/packages/flutter_map/versions/8.3.2). See [LICENSE](LICENSE) for the upstream BSD 3-Clause terms.

The local patch exposes the minimum fling speed through `InteractionOptions.flingAnimationMinVelocity`. The library default remains 800 logical pixels per second. The Dvizh raster map opts into 400. When upgrading, check for an upstream option before carrying the two-file patch forward.
