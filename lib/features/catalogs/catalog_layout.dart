import 'package:imageboard_models/imageboard_models.dart';

/// Width of one catalog column before the library wall's 190px density rule
/// adds another column. Phone panes stay at two columns; wider desktop panes
/// grow up to six.
const double kCatalogGridColumnTargetWidth = 190;

/// Fallback catalog thumb height when the OP attachment omits width/height.
const double kCatalogCardFallbackImageHeight = 122;

const double kCatalogGridPadding = 2;
const double kCatalogGridSpacing = 2;

/// Column count for the catalog dense grid from the pane's current width.
int catalogGridColumnCount(double maxWidth) {
  if (!maxWidth.isFinite || maxWidth <= 0) {
    return 2;
  }
  return (maxWidth / kCatalogGridColumnTargetWidth).floor().clamp(2, 6);
}

/// Image-box height for a catalog card. Uses the OP attachment aspect when
/// the API provided dimensions; otherwise [kCatalogCardFallbackImageHeight].
double catalogCardImageHeight({
  required double cardWidth,
  Attachment? attachment,
}) {
  final aspect = attachment?.aspectRatio;
  if (aspect != null && aspect > 0 && cardWidth.isFinite && cardWidth > 0) {
    return cardWidth / aspect;
  }
  return kCatalogCardFallbackImageHeight;
}
