/// Tabla que afecta a un reporte de Tableau (una fila por tabla o por
/// segmento), como en el detalle de la Bitácora de reportes de la web.
class TablaReporte {
  final String tabla;
  final String segmento;
  final String nivel; // error | demorado | ...
  final String etiqueta;
  final String control; // «Control de las 08:30 · columna X»
  final bool enBitacora; // ya tiene incidente de hoy en la Bitácora de errores

  const TablaReporte({
    required this.tabla,
    this.segmento = "",
    this.nivel = "",
    this.etiqueta = "",
    this.control = "",
    this.enBitacora = false,
  });

  factory TablaReporte.fromJson(Map<String, dynamic> json) => TablaReporte(
        tabla: (json["tabla"] ?? "").toString(),
        segmento: (json["segmento"] ?? "").toString(),
        nivel: (json["nivel"] ?? "").toString(),
        etiqueta: (json["etiqueta"] ?? "").toString(),
        control: (json["control"] ?? "").toString(),
        enBitacora: json["en_bitacora"] == true,
      );

  /// Como la nombra el monitor de Tablas: «tabla/SEGMENTO».
  String get nombre => segmento.isEmpty ? tabla : "$tabla/$segmento";
}

/// Un reporte de Tableau de la Bitácora de reportes, con su estado de ahora,
/// tal como lo devuelve OP_PROD con el comando `bitacora_reportes.resumen`.
class ReporteTableau {
  final String nombre;
  final String tipo; // workbook | datasource
  final String proyecto;
  final String nivel; // error | demorado | atrasado | pendiente | ok | sin_control | sin_linaje
  final String grupo; // error | atrasado | pendiente | ok | sin_control (los filtros)
  final String etiqueta; // «Error», «Atrasado», «Actualizando», «OK»...
  final String motivo; // la línea bajo el nombre
  final String notaTablas; // lo de sus tablas, cuando el estado lo da Tableau
  final String notaNivel;
  final String tableauTxt; // cómo va hoy en Tableau, en una frase
  final String tableauEstado; // ok | error | cancelado | atrasado | en_cola | corriendo | pendiente | ...
  final List<String> horas; // horas programadas de hoy en Tableau
  final String pedido;
  final String inicio;
  final String fin;

  /// Tarea de extracto en Tableau; vacía = lee los datos en vivo, no hay qué actualizar.
  final String tarea;

  /// Fuente publicada que usa el libro: la tarea es de esa fuente.
  final String via;
  final List<String> usa;
  final bool enCurso; // ya está en cola o actualizándose
  final bool convieneActualizar; // Tableau falló o va tarde y sus tablas están bien
  final String relanzado; // «Relanzado solo a las 11:05 porque…»
  final bool relanzadoOk;
  final List<String> correos; // en qué correos sale
  final List<TablaReporte> tablas;

  const ReporteTableau({
    required this.nombre,
    this.tipo = "",
    this.proyecto = "",
    this.nivel = "sin_control",
    this.grupo = "sin_control",
    this.etiqueta = "",
    this.motivo = "",
    this.notaTablas = "",
    this.notaNivel = "",
    this.tableauTxt = "",
    this.tableauEstado = "",
    this.horas = const [],
    this.pedido = "",
    this.inicio = "",
    this.fin = "",
    this.tarea = "",
    this.via = "",
    this.usa = const [],
    this.enCurso = false,
    this.convieneActualizar = false,
    this.relanzado = "",
    this.relanzadoOk = false,
    this.correos = const [],
    this.tablas = const [],
  });

  factory ReporteTableau.fromJson(Map<String, dynamic> json) => ReporteTableau(
        nombre: (json["nombre"] ?? "").toString(),
        tipo: (json["tipo"] ?? "").toString(),
        proyecto: (json["proyecto"] ?? "").toString(),
        nivel: (json["nivel"] ?? "sin_control").toString(),
        grupo: (json["grupo"] ?? "sin_control").toString(),
        etiqueta: (json["etiqueta"] ?? "").toString(),
        motivo: (json["motivo"] ?? "").toString(),
        notaTablas: (json["nota_tablas"] ?? "").toString(),
        notaNivel: (json["nota_nivel"] ?? "").toString(),
        tableauTxt: (json["tableau_txt"] ?? "").toString(),
        tableauEstado: (json["tableau_estado"] ?? "").toString(),
        horas: _textos(json["tableau_horas"]),
        pedido: (json["tableau_pedido"] ?? "").toString(),
        inicio: (json["tableau_inicio"] ?? "").toString(),
        fin: (json["tableau_fin"] ?? "").toString(),
        tarea: (json["tarea"] ?? "").toString(),
        via: (json["via"] ?? "").toString(),
        usa: _textos(json["usa"]),
        enCurso: json["en_curso"] == true,
        convieneActualizar: json["conviene_actualizar"] == true,
        relanzado: (json["relanzado"] ?? "").toString(),
        relanzadoOk: json["relanzado_ok"] == true,
        correos: _textos(json["correos"]),
        tablas: ((json["tablas"] as List?) ?? const [])
            .whereType<Map>()
            .map((t) => TablaReporte.fromJson(Map<String, dynamic>.from(t)))
            .toList(),
      );

  /// Se le puede pedir a Tableau que lo actualice (tiene tarea de extracto).
  bool get actualizable => tarea.isNotEmpty;

  /// «Libro», «Fuente publicada».
  String get tipoLegible => switch (tipo) {
        "workbook" => "Libro",
        "datasource" => "Fuente publicada",
        _ => "Reporte",
      };

  /// Las horas de hoy en una línea: «Programado 09:30 · terminó 09:42».
  String get horasTxt {
    final partes = <String>[
      if (horas.isNotEmpty) "Programado ${horas.join(", ")}",
      if (tableauEstado == "en_cola" && pedido.isNotEmpty) "en cola desde $pedido",
      if (tableauEstado == "corriendo" && (inicio.isNotEmpty || pedido.isNotEmpty))
        "actualizándose desde ${inicio.isNotEmpty ? inicio : pedido}",
      if (const {"ok", "error", "cancelado"}.contains(tableauEstado) && (fin.isNotEmpty || pedido.isNotEmpty))
        "${tableauEstado == "ok" ? "terminó" : tableauEstado == "error" ? "falló" : "se canceló"} ${fin.isNotEmpty ? fin : pedido}",
    ];
    return partes.join(" · ");
  }
}

List<String> _textos(Object? v) =>
    ((v as List?) ?? const []).map((x) => x.toString()).where((x) => x.isNotEmpty).toList();

/// La Bitácora de reportes completa: reportes (del peor al mejor) y
/// contadores por grupo, como la web.
class BitacoraReportes {
  final List<ReporteTableau> reportes;
  final Map<String, int> resumen; // error, atrasado, pendiente, ok, sin_control, total
  final String? generadoEn; // «2026-12-03 10:15:00»
  final int elegidos; // elegidos en el Monitor Tableau (0: salen los de los correos)
  final List<String> correos;
  final String? errorTableau; // Tableau no respondió: solo se ve lo de las tablas

  const BitacoraReportes({
    this.reportes = const [],
    this.resumen = const {},
    this.generadoEn,
    this.elegidos = 0,
    this.correos = const [],
    this.errorTableau,
  });

  factory BitacoraReportes.fromJson(Map<String, dynamic> json) {
    final error = (json["error_tableau"] ?? "").toString().trim();
    return BitacoraReportes(
      reportes: ((json["reportes"] as List?) ?? const [])
          .whereType<Map>()
          .map((r) => ReporteTableau.fromJson(Map<String, dynamic>.from(r)))
          .toList(),
      resumen: {
        for (final e in ((json["resumen"] as Map?) ?? const {}).entries) e.key.toString(): (e.value as num?)?.toInt() ?? 0,
      },
      generadoEn: json["generado_en"]?.toString(),
      elegidos: (json["elegidos"] as num?)?.toInt() ?? 0,
      correos: _textos(json["correos"]),
      errorTableau: error.isEmpty ? null : error,
    );
  }

  int cuenta(String grupo) => resumen[grupo] ?? 0;
  int get total => resumen["total"] ?? reportes.length;

  /// «10:15», la hora en que OP armó este estado.
  String? get vistoA {
    final g = generadoEn ?? "";
    return g.length >= 16 ? g.substring(11, 16) : null;
  }
}

/// Lo que responde Tableau al pedirle actualizar un reporte.
class PedidoTableau {
  final String nombre;
  final String pedido; // hora del pedido
  final String mensaje;

  const PedidoTableau({required this.nombre, required this.pedido, required this.mensaje});

  factory PedidoTableau.fromJson(Map<String, dynamic> json) => PedidoTableau(
        nombre: (json["nombre"] ?? "").toString(),
        pedido: (json["pedido"] ?? "").toString(),
        mensaje: (json["mensaje"] ?? "").toString(),
      );
}
