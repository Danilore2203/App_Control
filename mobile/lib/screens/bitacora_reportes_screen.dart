import "dart:async";

import "package:flutter/material.dart";

import "../models/reporte_tableau.dart";
import "../services/bitacora_reportes_service.dart";
import "../services/sesion_actual.dart";
import "../theme.dart";
import "../widgets/estado_vacio.dart";
import "../widgets/fondo_app.dart";
import "../widgets/indicador_ejecucion.dart";
import "../widgets/titulo_seccion.dart";

/// Bitácora de reportes como en la web (/bitacora-reportes): cómo va hoy cada
/// reporte de Tableau que se sigue (pendiente, atrasado, OK, error) y qué
/// tablas lo afectan. La ve cualquier usuario; «Actualizar en Tableau ahora»
/// es solo para administradores (el backend también lo exige).
class BitacoraReportesScreen extends StatefulWidget {
  const BitacoraReportesScreen({super.key, this.servicio, this.esAdmin});

  /// Para pruebas; en la app se usan el servicio real y la sesión actual.
  final BitacoraReportesService? servicio;
  final bool? esAdmin;

  @override
  State<BitacoraReportesScreen> createState() => _BitacoraReportesScreenState();
}

class _BitacoraReportesScreenState extends State<BitacoraReportesScreen> {
  static const _cada = Duration(minutes: 2); // OP lo guarda 1 min en caché
  static const _pedidoVence = Duration(minutes: 3);

  late final BitacoraReportesService _servicio = widget.servicio ?? BitacoraReportesService();
  late final bool _esAdmin = widget.esAdmin ?? SesionActual.esAdmin;

  late Future<BitacoraReportes> _future;
  BitacoraReportes? _datos;
  String? _filtro; // null = todos
  String? _avisoViejo; // no se pudo releer: lo de abajo es lo último visto
  final _abiertos = <String>{};
  // tarea -> (hora, cuándo): pedidos hechos aquí que Tableau todavía no muestra.
  final _pedidos = <String, (String, DateTime)>{};
  String? _pidiendo; // tarea que se está pidiendo ahora
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _future = _cargar();
    _timer = Timer.periodic(_cada, (_) {
      if (mounted) _recargar();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<BitacoraReportes> _cargar({bool refrescar = false}) async {
    try {
      final d = await _servicio.obtener(refrescar: refrescar);
      if (mounted) {
        setState(() {
          _datos = d;
          _avisoViejo = null;
        });
      }
      return d;
    } catch (e) {
      final anterior = _datos;
      if (anterior == null) rethrow;
      if (mounted) {
        setState(() => _avisoViejo =
            "No se pudo volver a leer el estado (${_limpio(e)}). Lo de abajo es lo visto a las ${anterior.vistoA ?? "?"}.");
      }
      return anterior;
    }
  }

  void _recargar({bool refrescar = false}) {
    final carga = _cargar(refrescar: refrescar);
    setState(() {
      _future = carga;
    });
  }

  static String _limpio(Object e) => e.toString().replaceFirst("Exception: ", "");

  static String _clave(ReporteTableau r) => "${r.tipo}|${r.nombre}";

  /// Hora del pedido hecho aquí mientras Tableau no lo muestre como trabajo.
  String? _pedidoVigente(ReporteTableau r) {
    final p = _pedidos[r.tarea];
    if (p == null) return null;
    final vencido = DateTime.now().difference(p.$2) > _pedidoVence;
    if (vencido || (r.pedido.isNotEmpty && r.pedido.compareTo(p.$1) >= 0)) {
      _pedidos.remove(r.tarea);
      return null;
    }
    return p.$1;
  }

  Future<void> _actualizar(ReporteTableau r) async {
    final nombre = r.via.isNotEmpty ? r.via : r.nombre;
    final String aviso;
    if (r.tablas.isNotEmpty) {
      aviso = "Ojo: una de sus tablas tiene problema en el monitor de Tablas. "
          "Si lo actualizas ahora, Tableau traerá los mismos datos.";
    } else if (r.convieneActualizar) {
      aviso = "Sus tablas están bien: al correr de nuevo su actualización, el reporte queda al día.";
    } else {
      aviso = "Tableau va a correr de nuevo la actualización de su extracto.";
    }
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("¿Actualizar en Tableau ahora?"),
        content: Text(
          "${r.via.isNotEmpty ? "«${r.nombre}» usa la fuente «${r.via}»: se actualiza esa fuente." : "«${r.nombre}»."}\n\n"
          "$aviso\n\nTableau lo pone en su cola y lo corre cuando pueda.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text("Cancelar")),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text("Actualizar")),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    setState(() => _pidiendo = r.tarea);
    try {
      final p = await _servicio.actualizarEnTableau(r.tarea, titulo: "Actualizar «$nombre»");
      if (!mounted) return;
      final hora = p.pedido.isNotEmpty ? p.pedido : TimeOfDay.now().format(context);
      setState(() => _pedidos[r.tarea] = (hora, DateTime.now()));
      // Para ver el trabajo nuevo ya registrado en Tableau.
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) _recargar(refrescar: true);
      });
    } catch (_) {
      // La barra flotante ya muestra el motivo (p. ej. «ya tiene una actualización en cola»).
      if (mounted) _recargar(refrescar: true);
    } finally {
      if (mounted) setState(() => _pidiendo = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Bitácora de reportes"),
        actions: [
          IconButton(
            tooltip: "Volver a leer de Tableau",
            onPressed: () => _recargar(refrescar: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<BitacoraReportes>(
        future: _future,
        builder: (context, snapshot) {
          final datos = _datos;
          if (datos == null && snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (datos == null && snapshot.hasError) {
            return EstadoVacio(
              icono: Icons.cloud_off_rounded,
              mensaje: "No se pudo leer el estado de los reportes",
              detalle: _limpio(snapshot.error!),
              colorIcono: colorScheme.error,
              onReintentar: _recargar,
            );
          }
          final d = datos ?? const BitacoraReportes();
          final visibles = _filtro == null ? d.reportes : d.reportes.where((r) => r.grupo == _filtro).toList();
          final aviso = _avisoViejo ??
              (d.errorTableau == null
                  ? null
                  : "Tableau no respondió (${d.errorTableau}): se muestra el estado de las tablas, "
                      "sin la hora en que se actualiza cada reporte.");
          return RefreshIndicator(
            onRefresh: () async {
              _recargar(refrescar: true);
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _Resumen(
                  datos: d,
                  seleccionado: _filtro,
                  onSeleccionar: (g) => setState(() => _filtro = _filtro == g ? null : g),
                ),
                if (aviso != null) ...[
                  const SizedBox(height: 12),
                  MensajeInline(aviso, color: StatusColors.advertencia, icono: Icons.warning_amber_rounded),
                ],
                const SizedBox(height: 16),
                TituloSeccion(
                  _filtro == null ? "Reportes de hoy" : "Reportes · ${_etiquetaGrupo(_filtro!)}",
                  accion: Text(
                    d.vistoA == null ? "${visibles.length}" : "${visibles.length} · visto ${d.vistoA}",
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                const SizedBox(height: 8),
                if (d.reportes.isEmpty)
                  EstadoVacio(
                    icono: Icons.menu_book_outlined,
                    mensaje: d.elegidos == 0 && d.correos.isEmpty
                        ? "Todavía no hay reportes que seguir"
                        : "Ningún reporte de Tableau lee una tabla con problema ahora",
                    detalle: d.elegidos == 0 && d.correos.isEmpty
                        ? "Un administrador los elige en el Monitor Tableau de la web."
                        : null,
                    colorIcono: colorScheme.onSurfaceVariant,
                  )
                else if (visibles.isEmpty)
                  EstadoVacio(
                    icono: Icons.filter_alt_off_outlined,
                    mensaje: "Ningún reporte ${_etiquetaGrupo(_filtro!).toLowerCase()} ahora",
                    colorIcono: colorScheme.onSurfaceVariant,
                  )
                else
                  for (final r in visibles)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TarjetaReporte(
                        reporte: r,
                        abierto: _abiertos.contains(_clave(r)),
                        onAlternar: () => setState(() {
                          if (!_abiertos.remove(_clave(r))) _abiertos.add(_clave(r));
                        }),
                        esAdmin: _esAdmin,
                        pedido: _pedidoVigente(r),
                        pidiendo: _pidiendo == r.tarea && r.tarea.isNotEmpty,
                        onActualizar: _pidiendo == null ? () => _actualizar(r) : null,
                      ),
                    ),
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: const SafeArea(child: IndicadorEjecucion()),
    );
  }
}

String _etiquetaGrupo(String grupo) => switch (grupo) {
      "error" => "Error",
      "atrasado" => "Atrasados",
      "pendiente" => "Pendientes",
      "ok" => "OK",
      _ => "Sin control",
    };

Color colorNivelReporte(String nivel, ColorScheme colorScheme) => switch (nivel) {
      "error" => StatusColors.critico,
      "demorado" || "atrasado" => StatusColors.advertencia,
      "pendiente" => StatusColors.info,
      "ok" => StatusColors.exitoso,
      _ => colorScheme.outline,
    };

IconData _iconoNivel(String nivel) => switch (nivel) {
      "error" => Icons.dangerous_outlined,
      "demorado" => Icons.schedule_rounded,
      "atrasado" => Icons.alarm_rounded,
      "pendiente" => Icons.hourglass_bottom_rounded,
      "ok" => Icons.check_circle_outline,
      _ => Icons.remove_circle_outline,
    };

class _Resumen extends StatelessWidget {
  const _Resumen({required this.datos, required this.seleccionado, required this.onSeleccionar});

  final BitacoraReportes datos;
  final String? seleccionado;
  final ValueChanged<String> onSeleccionar;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget tile(String grupo) => Expanded(
          child: Opacity(
            opacity: seleccionado == null || seleccionado == grupo ? 1 : 0.55,
            child: IndicadorTile(
              etiqueta: _etiquetaGrupo(grupo),
              valor: "${datos.cuenta(grupo)}",
              color: colorNivelReporte(grupo, colorScheme),
              icono: _iconoNivel(grupo),
              onTap: () => onSeleccionar(grupo),
            ),
          ),
        );
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: IndicadorTile(
                etiqueta: "Reportes",
                valor: "${datos.total}",
                icono: Icons.menu_book_outlined,
                onTap: seleccionado == null ? null : () => onSeleccionar(seleccionado!),
              ),
            ),
            const SizedBox(width: 8),
            tile("error"),
            const SizedBox(width: 8),
            tile("atrasado"),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            tile("pendiente"),
            const SizedBox(width: 8),
            tile("ok"),
            const SizedBox(width: 8),
            tile("sin_control"),
          ],
        ),
      ],
    );
  }
}

class _TarjetaReporte extends StatelessWidget {
  const _TarjetaReporte({
    required this.reporte,
    required this.abierto,
    required this.onAlternar,
    required this.esAdmin,
    required this.pedido,
    required this.pidiendo,
    required this.onActualizar,
  });

  final ReporteTableau reporte;
  final bool abierto;
  final VoidCallback onAlternar;
  final bool esAdmin;
  final String? pedido;
  final bool pidiendo;
  final VoidCallback? onActualizar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final r = reporte;
    final tono = colorNivelReporte(r.nivel, colorScheme);
    final tenue = theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.35);
    return Vidrio(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      blur: 10,
      onTap: onAlternar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CajaIcono(r.tipo == "workbook" ? Icons.auto_stories_outlined : Icons.storage_rounded, color: tono),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (r.motivo.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(r.motivo, maxLines: abierto ? null : 2, overflow: abierto ? null : TextOverflow.ellipsis, style: tenue),
                    ],
                    if (r.horasTxt.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        r.horasTxt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.tech(color: colorScheme.outline, fontSize: 11, letterSpacing: 0.1),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  PillEstado(r.etiqueta.isEmpty ? "Sin control" : r.etiqueta, color: tono, icono: _iconoNivel(r.nivel)),
                  const SizedBox(height: 6),
                  Icon(abierto ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: colorScheme.outline),
                ],
              ),
            ],
          ),
          if (r.notaTablas.isNotEmpty) ...[
            const SizedBox(height: 8),
            _Nota(r.notaTablas, color: colorNivelReporte(r.notaNivel.isEmpty ? "pendiente" : r.notaNivel, colorScheme)),
          ],
          if (abierto) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: colorScheme.outlineVariant),
            const SizedBox(height: 10),
            if (r.tablas.isNotEmpty) ...[
              Eyebrow(r.tablas.length == 1 ? "Tabla que lo afecta" : "Tablas que lo afectan"),
              const SizedBox(height: 6),
              for (final t in r.tablas) _FilaTabla(tabla: t),
              const SizedBox(height: 10),
            ],
            const Eyebrow("En Tableau"),
            const SizedBox(height: 4),
            Text(r.tableauTxt.isEmpty ? "Sin datos de cuándo se actualiza." : r.tableauTxt, style: tenue),
            if (r.relanzado.isNotEmpty) ...[
              const SizedBox(height: 6),
              _Nota(
                "${r.relanzado}.",
                color: r.relanzadoOk ? StatusColors.info : StatusColors.critico,
                icono: r.relanzadoOk ? Icons.autorenew_rounded : Icons.cancel_outlined,
              ),
            ],
            const SizedBox(height: 6),
            Text(
              [
                "${r.tipoLegible}${r.proyecto.isEmpty ? "" : " del proyecto ${r.proyecto}"}",
                if (r.usa.isNotEmpty) "Usa ${r.usa.join(", ")}",
                if (r.correos.isNotEmpty) "Sale en ${r.correos.join(", ")}",
              ].join(". "),
              style: theme.textTheme.labelSmall?.copyWith(color: colorScheme.outline, height: 1.35),
            ),
            _accion(context),
          ],
        ],
      ),
    );
  }

  /// «Actualizar en Tableau ahora», solo para administradores y solo si el
  /// reporte tiene una tarea de extracto que correr.
  Widget _accion(BuildContext context) {
    final r = reporte;
    if (!r.actualizable) return const SizedBox.shrink();
    Widget cuerpo;
    if (pedido != null) {
      cuerpo = _Nota(
        "Pedido a Tableau a las $pedido. Lo corre cuando su cola lo permita; aquí se ve en cuanto empiece.",
        color: StatusColors.info,
        icono: Icons.schedule_send_outlined,
      );
    } else if (r.enCurso) {
      cuerpo = _Nota(
        r.tableauEstado == "corriendo" ? "Ya se está actualizando en Tableau." : "Ya está en la cola de Tableau.",
        color: StatusColors.info,
        icono: Icons.autorenew_rounded,
      );
    } else if (!esAdmin) {
      return const SizedBox.shrink();
    } else {
      final icono = pidiendo
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.play_arrow_rounded);
      final texto = Text(pidiendo ? "Pidiendo a Tableau…" : "Actualizar en Tableau ahora");
      final alTocar = pidiendo ? null : onActualizar;
      cuerpo = SizedBox(
        width: double.infinity,
        // Destacado solo cuando actualizar arregla algo (Tableau falló o va tarde y sus tablas están bien).
        child: r.convieneActualizar
            ? FilledButton.icon(onPressed: alTocar, icon: icono, label: texto)
            : OutlinedButton.icon(onPressed: alTocar, icon: icono, label: texto),
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 12), child: cuerpo);
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto, {required this.color, this.icono = Icons.info_outline_rounded});

  final String texto;
  final Color color;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icono, size: 14, color: color)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            texto,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
          ),
        ),
      ],
    );
  }
}

class _FilaTabla extends StatelessWidget {
  const _FilaTabla({required this.tabla});

  final TablaReporte tabla;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tono = colorNivelReporte(tabla.nivel.isEmpty ? "demorado" : tabla.nivel, colorScheme);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(width: 3, height: 34, margin: const EdgeInsets.only(right: 9), color: tono),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tabla.nombre,
                  style: AppTextStyles.tech(color: colorScheme.onSurface, fontSize: 12, letterSpacing: 0.1),
                ),
                if (tabla.control.isNotEmpty || tabla.enBitacora)
                  Text(
                    [if (tabla.control.isNotEmpty) tabla.control, if (tabla.enBitacora) "ya está en la Bitácora de errores"].join(" · "),
                    style: theme.textTheme.labelSmall?.copyWith(color: colorScheme.outline, height: 1.3),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (tabla.etiqueta.isNotEmpty) PillEstado(tabla.etiqueta, color: tono),
        ],
      ),
    );
  }
}
