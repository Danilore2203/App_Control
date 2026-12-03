import "dart:async";

import "package:flutter/material.dart";

import "../models/control.dart";
import "../models/dag_airflow.dart";
import "../services/airflow_service.dart";
import "../theme.dart";
import "../utils/formato.dart";
import "estado_vacio.dart";
import "fondo_app.dart";
import "titulo_seccion.dart";

/// La pestaña Airflow, igual que el Monitor Airflow de la web (/airflow): las
/// mismas tarjetas (Todos, OK, Error, Corriendo, En cola, Reintentando) con la
/// misma regla para contarlas, y cada DAG con su última corrida y su duración.
/// Lee de OP en vivo; si OP no responde muestra lo del catálogo y lo avisa.
///
/// Es un sliver: va dentro del CustomScrollView del monitor.
class MonitorAirflow extends StatefulWidget {
  const MonitorAirflow({super.key, required this.catalogo, required this.onTocarDag, this.servicio});

  /// Los DAGs según el catálogo: respaldo si OP no responde.
  final List<Control> catalogo;
  final ValueChanged<String> onTocarDag;

  /// Para pruebas.
  final AirflowService? servicio;

  @override
  State<MonitorAirflow> createState() => _MonitorAirflowState();
}

class _MonitorAirflowState extends State<MonitorAirflow> {
  static const _cada = Duration(minutes: 2); // la respuesta pesa ~120 KB: no hace falta cada minuto

  late final AirflowService _servicio = widget.servicio ?? AirflowService();
  final _buscador = TextEditingController();
  MonitorAirflowDatos? _datos;
  String? _error;
  bool _cargando = false;
  String? _tarjeta; // null = todos
  bool _soloPausados = false;
  String _busqueda = "";
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cargar();
    _timer = Timer.periodic(_cada, (_) => _cargar());
  }

  @override
  void didUpdateWidget(MonitorAirflow anterior) {
    super.didUpdateWidget(anterior);
    // Se recargó el catálogo (deslizar para actualizar): se vuelve a leer el Airflow.
    if (!identical(anterior.catalogo, widget.catalogo)) _cargar(refrescar: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _buscador.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool refrescar = false}) async {
    if (_cargando) return;
    _cargando = true;
    try {
      final d = await _servicio.obtener(refrescar: refrescar);
      if (!mounted) return;
      setState(() {
        _datos = d;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst("Exception: ", "");
        // Sin datos en vivo todavía: lo del catálogo, para no dejar la pestaña vacía.
        if (_datos == null || !_datos!.enVivo) _datos = MonitorAirflowDatos.desdeCatalogo(widget.catalogo);
      });
    } finally {
      _cargando = false;
    }
  }

  bool _visible(DagAirflow d) {
    if (_busqueda.isNotEmpty && !"${d.dagId} ${d.owners.join(" ")}".toLowerCase().contains(_busqueda)) return false;
    if (_soloPausados && !d.pausado) return false;
    final t = _tarjeta;
    if (t == null) return true;
    if (d.tarjeta != t) return false;
    // Como en la web: Error y OK cuentan solo DAGs activos; los pausados salen con «Solo pausados».
    if ((d.categoria == "error_pausado" || d.categoria == "ok_pausado") && !_soloPausados) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final datos = _datos;
    if (datos == null) {
      return const SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
      );
    }
    final visibles = datos.dags.where(_visible).toList();
    final avisos = <String>[
      if (datos.cuenta("otro") > 0) "${datos.cuenta("otro")} sin última corrida o en otro estado",
      if (datos.cuenta("error_pausado") > 0)
        "${datos.cuenta("error_pausado")} pausados con la última corrida fallida no cuentan en Error",
      if (datos.cuenta("ok_pausado") > 0) "${datos.cuenta("ok_pausado")} pausados con la última corrida buena no cuentan en OK",
    ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!datos.enVivo) ...[
                  MensajeInline(
                    "No se pudo leer el Monitor Airflow de OP (${_error ?? "sin respuesta"}). "
                    "Se muestra lo del catálogo: puede no coincidir con la web.",
                    color: StatusColors.advertencia,
                    icono: Icons.warning_amber_rounded,
                  ),
                  const SizedBox(height: 10),
                ] else if (_error != null) ...[
                  MensajeInline(
                    "No se pudo volver a leer el Airflow ($_error). Lo de abajo es lo visto a las ${datos.vistoA ?? "?"}.",
                    color: StatusColors.advertencia,
                    icono: Icons.warning_amber_rounded,
                  ),
                  const SizedBox(height: 10),
                ],
                _Tarjetas(
                  datos: datos,
                  seleccionada: _tarjeta,
                  onSeleccionar: (t) => setState(() => _tarjeta = _tarjeta == t ? null : t),
                ),
                if (avisos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    "${avisos.join(" · ")}.",
                    style: theme.textTheme.labelSmall?.copyWith(color: colorScheme.outline, height: 1.35),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _buscador,
                  onChanged: (v) => setState(() => _busqueda = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
                    hintText: "Buscar DAG u owner…",
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _busqueda.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _buscador.clear();
                              setState(() => _busqueda = "");
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text("DAGs", style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        datos.vistoA == null
                            ? formatearMiles(visibles.length)
                            : "${formatearMiles(visibles.length)} · visto ${datos.vistoA}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(color: colorScheme.outline, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text("Solo pausados"),
                      avatar: const Icon(Icons.pause_circle_outline, size: 16),
                      selected: _soloPausados,
                      onSelected: (v) => setState(() => _soloPausados = v),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        if (visibles.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: EstadoVacio(
                icono: Icons.filter_alt_off_outlined,
                mensaje: "Ningún DAG con estos filtros",
                colorIcono: colorScheme.outline,
              ),
            ),
          )
        else
          SliverList.separated(
            itemCount: visibles.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) => Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, i == visibles.length - 1 ? 12 : 0),
              child: _FilaDag(dag: visibles[i], onTap: () => widget.onTocarDag(visibles[i].dagId)),
            ),
          ),
      ],
    );
  }
}

/// Color de cada tarjeta, como en la web.
Color colorTarjetaAirflow(String tarjeta, ColorScheme colorScheme) => switch (tarjeta) {
      "ok" => StatusColors.exitoso,
      "error" => StatusColors.critico,
      "corriendo" => StatusColors.info,
      "en_cola" => StatusColors.demorado,
      "reintentando" => StatusColors.advertencia,
      _ => colorScheme.outline,
    };

class _Tarjetas extends StatelessWidget {
  const _Tarjetas({required this.datos, required this.seleccionada, required this.onSeleccionar});

  final MonitorAirflowDatos datos;
  final String? seleccionada;
  final ValueChanged<String> onSeleccionar;

  static const _todas = <(String, String, IconData)>[
    ("ok", "OK", Icons.check_rounded),
    ("error", "Error", Icons.close_rounded),
    ("corriendo", "Corriendo", Icons.play_circle_outline),
    ("en_cola", "En cola", Icons.layers_outlined),
    ("reintentando", "Reintentando", Icons.replay_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget tile((String, String, IconData) t) => Expanded(
          child: Opacity(
            opacity: seleccionada == null || seleccionada == t.$1 ? 1 : 0.55,
            child: IndicadorTile(
              etiqueta: t.$2,
              valor: formatearMiles(datos.cuenta(t.$1)),
              color: colorTarjetaAirflow(t.$1, colorScheme),
              icono: t.$3,
              onTap: () => onSeleccionar(t.$1),
            ),
          ),
        );
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: IndicadorTile(
                etiqueta: "Todos",
                valor: formatearMiles(datos.total),
                icono: Icons.account_tree_outlined,
                onTap: seleccionada == null ? null : () => onSeleccionar(seleccionada!),
              ),
            ),
            const SizedBox(width: 8),
            tile(_todas[0]),
            const SizedBox(width: 8),
            tile(_todas[1]),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            tile(_todas[2]),
            const SizedBox(width: 8),
            tile(_todas[3]),
            const SizedBox(width: 8),
            tile(_todas[4]),
          ],
        ),
      ],
    );
  }
}

class _FilaDag extends StatelessWidget {
  const _FilaDag({required this.dag, required this.onTap});

  final DagAirflow dag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tono = colorTarjetaAirflow(dag.tarjeta, colorScheme);
    final ultima = fechaCatalogo(dag.inicio);
    final duracion = dag.duracionSeg != null
        ? "${duracionCorta(dag.duracionSeg)}${dag.enCurso ? " (en curso)" : ""}"
        : duracionEntre(dag.inicio, dag.fin);
    final detalle = <String>[
      if (ultima != null) "Última corrida: $ultima" else "Sin corridas",
      if (duracion != null) duracion,
      if (dag.tipoCorrida.isNotEmpty) dag.tipoCorrida,
    ].join("  ·  ");
    return Vidrio(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      blur: 10,
      onTap: onTap,
      child: Row(
        children: [
          Container(width: 4, height: 38, margin: const EdgeInsets.only(right: 12), color: tono),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dag.dagId,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  detalle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
                if (dag.owners.isNotEmpty)
                  Text(
                    dag.owners.join(", "),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: colorScheme.outline),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              PillEstado(dag.estadoTxt, color: tono),
              if (dag.pausado) ...[
                const SizedBox(height: 5),
                PillEstado("Pausado", color: colorScheme.outline, icono: Icons.pause_rounded),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
