import 'package:flutter/widgets.dart';

bool usesTabletLayout(BuildContext context, double width) {
  return width >= 720 && MediaQuery.sizeOf(context).shortestSide >= 600;
}
