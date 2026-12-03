import "control.dart";

/// Un DAG tal como lo pinta el Monitor Airflow de la web: su última corrida
/// y la tarjeta en la que cuenta. Lo devuelve OP_PROD con `airflow.resumen`.
class DagAirflow {
  final String dagId;
  final String estado; // last_state de Airflow (success, failed, running, queued...); '' = sin corridas

  /// ok | error | corriendo | en_cola | reintentando | otro | error_pausado | ok_pausado
  final String categoria;
  final bool pausado;
  final List<String> owners;
  final String? inicio; // «2026-12-03 09:00:01», hora de Bolivia
  final String? fin;
  final int? duracionSeg;
  final bool enCurso;
  final String tipoCorrida; // scheduled | manual | ...

  const DagAirflow({
    required this.dagId,
    this.estado = "",
    this.categoria = "otro",
    this.pausado = false,
    this.owners = const [],
    this.inicio,
    this.fin,
    this.duracionSeg,
    this.enCurso = false,
    this.tipoCorrida = "",
  });

  factory DagAirflow.fromJson(Map<String, dynamic> json) => DagAirflow(
        dagId: (json["dag_id"] ?? "").toString(),
        estado: (json["estado"] ?? "").toString(),
        categoria: (json["categoria"] ?? "otro").toString(),
        pausado: json["pausado"] == true,
        owners: ((json["owners"] as List?) ?? const []).map((o) => o.toString()).toList(),
        inicio: _texto(json["inicio"]),
        fin: _texto(json["fin"]),
        duracionSeg: (json["duracion_seg"] as num?)?.toInt(),
        enCurso: json["en_curso"] == true,
        tipoCorrida: (json["tipo_corrida"] ?? "").toString(),
      );

  /// Respaldo cuando OP no responde: el DAG según el catálogo (sin saber si
  /// está pausado ni su duración exacta).
  factory DagAirflow.desdeCatalogo(Control c) {
    final e = c.estado.trim().toUpperCase();
    final (estado, categoria) = switch (e) {
      "OK" => ("success", "ok"),
      "ERROR" => ("failed", "error"),
      "RUNNING" => ("running", "corriendo"),
      "DEMORADO" => ("queued", "en_cola"),
      _ => ("", "otro"),
    };
    return DagAirflow(dagId: c.nombre, estado: estado, categoria: categoria, pausado: e == "PAUSADO", inicio: c.horaLog, fin: c.horaFin);
  }

  /// Texto del estado como en la web; «Sin corridas» si nunca corrió.
  String get estadoTxt => estado.isEmpty ? "Sin corridas" : estado.replaceAll("_", " ");

  /// Tarjeta a la que pertenece sin mirar si está pausado (para el filtro
  /// «Solo pausados», donde un pausado fallido sí sale en Error).
  String get tarjeta => switch (categoria) {
        "error_pausado" => "error",
        "ok_pausado" => "ok",
        _ => categoria,
      };
}

String? _texto(Object? v) {
  final s = v?.toString().trim() ?? "";
  return s.isEmpty ? null : s;
}

/// El Monitor Airflow completo: los DAGs y los contadores de las tarjetas.
class MonitorAirflowDatos {
  final List<DagAirflow> dags;
  final Map<String, int> conteo;
  final String? generadoEn;
  final int inactivos; // DAGs que Airflow ya no carga (no se listan)

  /// false = respaldo armado con el catálogo porque OP no respondió.
  final bool enVivo;

  const MonitorAirflowDatos({
    this.dags = const [],
    this.conteo = const {},
    this.generadoEn,
    this.inactivos = 0,
    this.enVivo = true,
  });

  factory MonitorAirflowDatos.fromJson(Map<String, dynamic> json) => MonitorAirflowDatos(
        dags: ((json["dags"] as List?) ?? const [])
            .whereType<Map>()
            .map((d) => DagAirflow.fromJson(Map<String, dynamic>.from(d)))
            .toList(),
        conteo: {
          for (final e in ((json["conteo"] as Map?) ?? const {}).entries) e.key.toString(): (e.value as num?)?.toInt() ?? 0,
        },
        generadoEn: json["generado_en"]?.toString(),
        inactivos: (json["inactivos"] as num?)?.toInt() ?? 0,
      );

  factory MonitorAirflowDatos.desdeCatalogo(List<Control> controles) {
    final dags = controles.map(DagAirflow.desdeCatalogo).toList();
    final conteo = <String, int>{"total": dags.length};
    for (final d in dags) {
      conteo[d.categoria] = (conteo[d.categoria] ?? 0) + 1;
    }
    return MonitorAirflowDatos(dags: dags, conteo: conteo, enVivo: false);
  }

  /// El monitor es de DAGs activos: un pausado no entra en ninguna tarjeta ni
  /// en «Todos». Se cuenta sobre la lista (y no con `conteo`) porque el «otro»
  /// y el «total» de OP incluyen pausados.
  int cuenta(String categoria) => dags.where((d) => !d.pausado && d.categoria == categoria).length;
  int get pausados => dags.where((d) => d.pausado).length;
  int get total => dags.length - pausados;

  /// «10:15», la hora en que OP leyó el Airflow.
  String? get vistoA {
    final g = generadoEn ?? "";
    return g.length >= 16 ? g.substring(11, 16) : null;
  }
}
