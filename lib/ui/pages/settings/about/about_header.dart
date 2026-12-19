// ciyue-web: the DictBund picture and name at the top of the About page.

import "package:material_ui/material_ui.dart";

class AboutHeader extends StatelessWidget {
  const AboutHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Image.asset(
          "assets/about.webp",
          height: 180,
          fit: BoxFit.contain,
          semanticLabel: "DictBund",
          errorBuilder: (_, _, _) => const SizedBox(height: 180),
        ),
        const SizedBox(height: 8),
        Text("DictBund", style: theme.textTheme.headlineSmall),
      ],
    );
  }
}
