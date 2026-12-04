import "package:app_controles/models/control.dart";
import "package:app_controles/models/dag_airflow.dart";
import "package:app_controles/services/airflow_service.dart";
import "package:app_controles/widgets/monitor_airflow.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

const _json = {
  "generado_en": "2026-12-03 10:15:00",
  "inactivos": 198,
  "conteo": {"ok": 1, "error": 1, "corriendo": 1, "en_cola": 0, "reintentando": 0, "otro": 0, "error_pausado": 1, "ok_pausado": 0, "total": 4},
  "dags": [
    {"dag_id": "dag_ok", "estado": "success", "categoria": "ok", "pausado": false, "owners": ["ana"], "inicio": "2026-12-03 09:00:01", "fin": "2026-12-03 09:02:01", "duracion_seg": 120, "en_curso": false, "tipo_corrida": "scheduled"},
    {"dag_id": "dag_falla", "estado": "failed", "categoria": "error", "pausado": false, "owners": [], "inicio": "2026-12-03 08:00:00", "fin": "2026-12-03 08:00:06", "duracion_seg": 6, "en_curso": false},
    {"dag_id": "dag_corre", "estado": "running", "categoria": "corriendo", "pausado": false, "inicio": "2026-12-03 10:00:00", "fin": null, "duracion_seg": 900, "en_curso": true},
    {"dag_id": "dag_pausado_falla", "estado": "failed", "categoria": "error_pausado", "pausado": true},
  ],
};

class _ServicioFalso extends AirflowService {
  _ServicioFalso({this.falla = false});

  final bool falla;

  @override
  Future<MonitorAirflowDatos> obtener({bool refrescar = false}) async {
    if (falla) throw Exception("OP_PROD no respondió");
    return MonitorAirflowDatos.fromJson(_json);
  }
}

Control _control(String nombre, String estado, String color) => Control(
      id: nombre.hashCode,
      nombre: nombre,
      fuente: "AIRFLOW",
      estado: estado,
      color: color,
      snapshotFecha: DateTime(2026, 12, 3),
      snapshotTs: DateTime(2026, 12, 3, 10),
    );

Future<List<String>> _abrir(WidgetTester tester, AirflowService servicio, {List<Control> catalogo = const []}) async {
  tester.view.physicalSize = const Size(720, 3600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final tocados = <String>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [MonitorAirflow(catalogo: catalogo, onTocarDag: tocados.add, servicio: servicio)],
      ),
    ),
  ));
  await tester.pump();
  return tocados;
}

void main() {
  test("MonitorAirflowDatos lee los DAGs y las tarjetas como los manda OP_PROD", () {
    final d = MonitorAirflowDatos.fromJson(_json);
    // Solo activos: el pausado no entra en «Todos» ni en ninguna tarjeta.
    expect((d.total, d.cuenta("ok"), d.cuenta("error"), d.cuenta("corriendo"), d.pausados, d.vistoA, d.inactivos),
        (3, 1, 1, 1, 1, "10:15", 198));
    expect((d.dags[2].enCurso, d.dags[2].duracionSeg, d.dags[3].tarjeta, d.dags[3].pausado), (true, 900, "error", true));
  });

  test("sin OP, el respaldo sale del catálogo", () {
    final d = MonitorAirflowDatos.desdeCatalogo([
      _control("a", "OK", "green"),
      _control("b", "ERROR", "red"),
      _control("c", "PAUSADO", "gray"),
    ]);
    expect((d.enVivo, d.total, d.cuenta("ok"), d.cuenta("error"), d.cuenta("otro"), d.pausados), (false, 2, 1, 1, 0, 1));
    expect(d.dags[2].pausado, isTrue);
  });

  testWidgets("muestra las tarjetas de la web y la tarjeta Error no trae los pausados", (tester) async {
    final tocados = await _abrir(tester, _ServicioFalso());
    for (final t in ["Todos", "OK", "Error", "Corriendo", "En cola", "Reintentando"]) {
      expect(find.text(t.toUpperCase()), findsOneWidget, reason: t); // la etiqueta va en mayúsculas
    }
    expect(find.textContaining("1 pausados no se cuentan ni se listan"), findsOneWidget);
    expect(find.text("dag_ok"), findsOneWidget);
    expect(find.text("dag_pausado_falla"), findsNothing); // solo activos

    // Las tarjetas suman «Todos».
    final d = MonitorAirflowDatos.fromJson(_json);
    expect(["ok", "error", "corriendo", "en_cola", "reintentando", "otro"].fold<int>(0, (s, c) => s + d.cuenta(c)), d.total);

    await tester.tap(find.text("ERROR"));
    await tester.pump();
    expect(find.text("dag_falla"), findsOneWidget);
    expect(find.text("dag_pausado_falla"), findsNothing);
    expect(find.text("dag_ok"), findsNothing);

    await tester.tap(find.text("Solo pausados"));
    await tester.pump();
    expect(find.text("dag_pausado_falla"), findsOneWidget);
    expect(find.text("dag_falla"), findsNothing);

    await tester.tap(find.text("dag_pausado_falla"));
    expect(tocados, ["dag_pausado_falla"]);
  });

  testWidgets("si OP no responde muestra lo del catálogo y lo avisa", (tester) async {
    await _abrir(tester, _ServicioFalso(falla: true), catalogo: [_control("dag_cat", "ERROR", "red")]);
    expect(find.textContaining("Se muestra lo del catálogo"), findsOneWidget);
    expect(find.text("dag_cat"), findsOneWidget);
  });
}
