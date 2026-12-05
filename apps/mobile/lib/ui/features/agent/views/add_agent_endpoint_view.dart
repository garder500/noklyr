import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_controller.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_form.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_save.dart';

/// Creates a new assistant — or edits an existing one when [initialEndpoint]
/// is provided. A single "Fournisseur" dropdown drives the visible fields.
class AddAgentEndpointView extends StatefulWidget {
  const AddAgentEndpointView({
    super.key,
    required this.viewModel,
    this.initialEndpoint,
  });

  final AgentViewModel viewModel;

  /// Assistant being edited; `null` means creation.
  final AgentEndpoint? initialEndpoint;

  @override
  State<AddAgentEndpointView> createState() => _AddAgentEndpointViewState();
}

class _AddAgentEndpointViewState extends State<AddAgentEndpointView> {
  final _formKey = GlobalKey<FormState>();
  late final _form = AgentEndpointFormController(
    initialEndpoint: widget.initialEndpoint,
  );

  List<RemoteModelInfo> _fetchedModels = const [];
  bool _fetching = false;
  String? _fetchError;
  String? _formError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _form.onChanged = _refresh;
  }

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _fetchModels() async {
    final url = _form.url.text.trim();
    if (url.isEmpty || _fetching) return;
    setState(() {
      _fetching = true;
      _fetchError = null;
    });
    try {
      final models = await widget.viewModel.fetchAvailableModelsInfo(
        kind: _form.kind,
        baseUrl: url,
        apiKey: _form.apiKey.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _fetchedModels = models;
        if (models.isNotEmpty && _form.model.text.trim().isEmpty) {
          _form.setModel(models.first.id);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _fetchError = 'Liste des modèles indisponible : $e');
      }
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _formError = null;
    });
    final contextWindow = _fetchedModels
        .where((m) => m.id == _form.model.text.trim())
        .firstOrNull
        ?.contextWindow;
    try {
      final saved = await saveAgentEndpoint(
        form: _form,
        viewModel: widget.viewModel,
        contextWindow: contextWindow,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on AgentEndpointSaveException catch (e) {
      if (mounted) setState(() => _formError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _formError = 'Enregistrement impossible : $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(_form.isEditing ? "Modifier l'assistant" : 'Nouvel assistant'),
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              AgentEndpointFormFields(
                form: _form,
                fetchedModels: _fetchedModels,
                fetching: _fetching,
                fetchError: _fetchError,
                formError: _formError,
                saving: _saving,
                mcpServers: widget.viewModel.mcpServers
                    .where((server) => server.enabled)
                    .toList(),
                onFetch: _fetchModels,
                onDismissFetchError: () =>
                    setState(() => _fetchError = null),
                onDismissFormError: () => setState(() => _formError = null),
                onSave: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
