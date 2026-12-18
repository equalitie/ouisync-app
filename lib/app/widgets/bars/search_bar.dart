import 'package:material_ui/material_ui.dart';

import '../../utils/utils.dart';

class SearchBar extends StatefulWidget {
  @override
  State<SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<SearchBar> {
  @override
  Widget build(BuildContext context) {
    return Container(
      child: Row(
        children: [
          const Expanded(child: Text('<search>', textAlign: TextAlign.center)),
          Fields.actionIcon(
            const Icon(Icons.search_outlined),
            onPressed: () {},
            size: Dimensions.sizeIconAverage,
            color: Colors.black,
          ),
        ],
      ),
    );
  }
}
