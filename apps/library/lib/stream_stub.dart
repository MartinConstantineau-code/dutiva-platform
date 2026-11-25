import 'stream.dart';

/// No browser: no stream.
bool canStream(String mime) => false;

Streamer? openStream(StreamPlan plan) => null;
