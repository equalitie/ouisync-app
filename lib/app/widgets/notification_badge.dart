import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ouisync_app/app/cubits/lan_access.dart'
    show LanAccessCubit, LanAccessState;
import 'package:ouisync_app/app/utils/constants.dart';

import '../cubits/mount.dart';
import '../cubits/power_control.dart';
import '../cubits/upgrade_exists.dart';
import '../cubits/error.dart' show ErrorCubit, ErrorCubitState;
import '../utils/fields.dart';

class NotificationBadge extends StatelessWidget {
  const NotificationBadge({
    required this.child,
    required this.mount,
    required this.errorCubit,
    required this.powerControl,
    required this.upgradeExists,
    required this.lanAccess,
    this.moveDownwards = 0,
    this.moveRight = 0,
    super.key,
  });

  final Widget child;
  final double moveDownwards;
  final double moveRight;

  final MountCubit mount;
  final ErrorCubit errorCubit;
  final PowerControl powerControl;
  final UpgradeExistsCubit upgradeExists;
  final LanAccessCubit lanAccess;

  @override
  Widget build(BuildContext context) => BlocBuilder<MountCubit, MountState>(
    bloc: mount,
    builder: (context, mountState) => BlocBuilder<ErrorCubit, ErrorCubitState>(
      bloc: errorCubit,
      builder: (context, errorCubitState) =>
          BlocBuilder<PowerControl, PowerControlState>(
            bloc: powerControl,
            builder: (context, powerControlState) =>
                BlocBuilder<UpgradeExistsCubit, bool>(
                  bloc: upgradeExists,
                  builder: (context, upgradeExistsState) =>
                      BlocBuilder<LanAccessCubit, LanAccessState>(
                        bloc: lanAccess,
                        builder: (context, lanAccessState) {
                          Color? color;

                          if (upgradeExistsState) {
                            color = Constants.errorColor;
                          } else if (errorCubitState.errorHappened) {
                            color = Constants.errorColor;
                          } else if (mountState is MountStateFailure) {
                            color = Constants.errorColor;
                          } else if (!(powerControlState
                                  .isInternetConnectivityEnabled ??
                              true)) {
                            color = Constants.warningColor;
                          } else if (lanAccessState == LanAccessState.denied) {
                            color = Constants.warningColor;
                          }

                          if (color != null) {
                            return Fields.addBadge(
                              child,
                              color: color,
                              moveDownwards: moveDownwards,
                              moveRight: moveRight,
                            );
                          } else {
                            return child;
                          }
                        },
                      ),
                ),
          ),
    ),
  );
}
