import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../utils/utils.dart';

class ActionsDialog extends StatelessWidget {
  const ActionsDialog({required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Dialog(
    child: Stack(
      children: <Widget>[
        Container(
          width: Platform.isAndroid
              ? null
              : Dimensions.sizeModalDialogWidthDesktop,
          padding: Dimensions.paddingDialog,
          decoration: BoxDecoration(
            shape: BoxShape.rectangle,
            color: Colors.white,
            borderRadius: BorderRadiusDirectional.circular(
              Dimensions.radiusSmall,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black,
                offset: Offset(0, 10),
                blurRadius: Dimensions.radiusBig / 2,
              ),
            ],
          ),
          child: LayoutBuilder(
            builder:
                (BuildContext context, BoxConstraints viewportConstraints) {
                  return SingleChildScrollView(
                    reverse: true,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: viewportConstraints.minHeight,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Fields.constrainedText(
                            title,
                            flex: 0,
                            style: context.theme.appTextStyle.titleMedium,
                            maxLines: 2,
                          ),
                          Dimensions.spacingVertical,
                          body,
                        ],
                      ),
                    ),
                  );
                },
          ),
        ),
      ],
    ),
  );
}
