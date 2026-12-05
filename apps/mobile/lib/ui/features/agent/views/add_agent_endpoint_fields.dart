import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

/// Shared monochrome text field used by every provider block.
Widget providerTextField(
  BuildContext context, {
  required TextEditingController controller,
  required String label,
  String? hint,
  String? helper,
  String? Function(String?)? validator,
  bool obscure = false,
  int maxLines = 1,
  TextInputType? keyboardType,
  Key? fieldKey,
  ValueChanged<String>? onChanged,
}) {
  final cs = Theme.of(context).colorScheme;
  return TextFormField(
    key: fieldKey,
    controller: controller,
    obscureText: obscure,
    maxLines: obscure ? 1 : maxLines,
    keyboardType: keyboardType,
    onChanged: onChanged,
    style: NoklyrTheme.monoStyle(
      context,
      fontSize: 12,
    ).copyWith(color: cs.onSurface),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
    ),
    validator: validator,
  );
}

String? requiredField(String? value) =>
    (value == null || value.trim().isEmpty) ? 'Champ requis' : null;

String? requiredModel(String? value) =>
    (value == null || value.trim().isEmpty) ? 'Modèle requis' : null;

/// Cloudflare AI Gateway block: account, gateway, route, gateway token and a
/// live preview of the URL that will be stored.
Widget cloudflareFields(
  BuildContext context, {
  required TextEditingController accountCtrl,
  required TextEditingController gatewayCtrl,
  required TextEditingController tokenCtrl,
  required CloudflareRoute route,
  required ValueChanged<CloudflareRoute> onRouteChanged,
  required String? previewUrl,
  required String? error,
  required VoidCallback onDismissError,
}) {
  final cs = Theme.of(context).colorScheme;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'PASSERELLE CLOUDFLARE',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 10),
      providerTextField(
        context,
        controller: accountCtrl,
        label: 'ID de compte Cloudflare',
        hint: 'ex. 023e105f4ecef8ad9ca31a8372d0c353',
        validator: (value) => (value == null || value.trim().isEmpty)
            ? 'Compte Cloudflare requis'
            : null,
      ),
      const SizedBox(height: 12),
      providerTextField(
        context,
        controller: gatewayCtrl,
        label: 'ID de la passerelle (gateway)',
        hint: 'ex. noklyr-prod',
        validator: (value) => (value == null || value.trim().isEmpty)
            ? 'Gateway ID requis'
            : null,
      ),
      const SizedBox(height: 12),
      InputDecorator(
        decoration: const InputDecoration(labelText: 'Route Cloudflare'),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<CloudflareRoute>(
            key: const Key('cloudflare-route-dropdown'),
            value: route,
            isExpanded: true,
            items: [
              for (final item in CloudflareRoute.values)
                DropdownMenuItem(value: item, child: Text(item.label)),
            ],
            onChanged: (value) {
              if (value != null) onRouteChanged(value);
            },
          ),
        ),
      ),
      const SizedBox(height: 12),
      providerTextField(
        context,
        controller: tokenCtrl,
        label: 'Jeton de la passerelle (facultatif)',
        hint: 'cf-aig-authorization : Bearer …',
        obscure: true,
      ),
      if (previewUrl != null) ...[
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outline),
          ),
          child: Text(
            previewUrl,
            key: const Key('cloudflare-url-preview'),
            style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
          ),
        ),
      ],
      if (error != null) ...[
        const SizedBox(height: 10),
        NoklyrErrorBanner(message: error, onDismiss: onDismissError),
      ],
    ],
  );
}

/// OpenRouter attribution headers and provider routing order.
Widget openRouterFields(
  BuildContext context, {
  required TextEditingController appNameCtrl,
  required TextEditingController siteUrlCtrl,
  required TextEditingController providerOrderCtrl,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Text(
        'OPENROUTER · MÉTADONNÉES (FACULTATIF)',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      providerTextField(
        context,
        controller: appNameCtrl,
        label: 'Nom de l’application',
        hint: 'En-tête X-Title',
      ),
      const SizedBox(height: 12),
      providerTextField(
        context,
        controller: siteUrlCtrl,
        label: 'URL du site',
        hint: 'En-tête HTTP-Referer — https://…',
      ),
      const SizedBox(height: 12),
      providerTextField(
        context,
        controller: providerOrderCtrl,
        label: 'Ordre des fournisseurs (facultatif)',
        hint: 'deepseek, together, fireworks',
      ),
    ],
  );
}

/// Horizontally scrollable list of models returned by the provider's /models
/// endpoint; tapping one fills the model field.
Widget fetchedModelsChips(
  BuildContext context, {
  required List<RemoteModelInfo> models,
  required String selected,
  required ValueChanged<String> onSelected,
}) {
  final cs = Theme.of(context).colorScheme;
  return SizedBox(
    height: 36,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: models.length,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (ctx, i) {
        final item = models[i];
        final isSelected = selected == item.id;
        final label = item.contextWindow == null
            ? item.id
            : '${item.id} (${ContextMeter.short(item.contextWindow!)})';
        return ChoiceChip(
          label: Text(
            label,
            style: NoklyrTheme.monoStyle(ctx, fontSize: 11).copyWith(
              color: isSelected ? cs.onPrimary : cs.onSurfaceVariant,
            ),
          ),
          selected: isSelected,
          selectedColor: cs.primary,
          onSelected: (_) => onSelected(item.id),
        );
      },
    ),
  );
}

/// Free-form extra HTTP headers, one `Clé: valeur` per line.
Widget extraHeadersField(
  BuildContext context, {
  required TextEditingController controller,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Text(
        'EN-TÊTES HTTP SUPPLÉMENTAIRES',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      providerTextField(
        context,
        controller: controller,
        label: 'En-têtes supplémentaires',
        hint: 'X-Clé: valeur (un par ligne)',
        maxLines: 3,
      ),
    ],
  );
}
