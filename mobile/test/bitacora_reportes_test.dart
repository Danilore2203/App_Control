import "package:app_controles/models/reporte_tableau.dart";
import "package:app_controles/screens/bitacora_reportes_screen.dart";
import "package:app_controles/services/bitacora_reportes_service.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

const _json = {
  "generado_en": "2026-12-03 10:15:00",
  "elegidos": 2,
  "correos": ["Resumen diario"],
  "resumen": {"error": 1, "atrasado": 0, "pendiente": 0, "ok": 1, "sin_control": 0, "total": 2},
  "error_tableau": null,
  "reportes": [
    {
      "nombre": "Ventas diarias",
      "tipo": "workbook",
      "proyecto": "Comercial",
      "nivel": "error",
      "grupo": "error",
      "etiqueta": "Error",
      "motivo": "La actualización de hoy falló a las 09:42",
      "tableau_txt": "La actualización de hoy falló a las 09:42",
      "tableau_estado": "error",
      "tableau_horas": ["09:30"],
      "tableau_pedido": "09:30",
      "tableau_fin": "09:42",
      "tarea": "aaaa-1111",
      "via": "",
      "en_curso": false,
      "conviene_actualizar": true,
      "correos": ["Resumen diario"],
      "tablas": [],
    },
    {
      "nombre": "Churn",
      "tipo": "datasource",
      "nivel": "ok",
      "grupo": "ok",
      "etiqueta": "OK",
      "motivo": "Actualizado a las 08:05",
      "tableau_estado": "ok",
      "tableau_horas": ["08:00"],
      "tableau_fin": "08:05",
      "tarea": "",
      "tablas": [
        {"tabla": "silver.fact_churn", "segmento": "GSCLTE", "nivel": "demorado", "etiqueta": "Demorado", "control": "Control de las 08:30", "en_bitacora": true},
      ],
    },
  ],
};

class _ServicioFalso extends BitacoraReportesService {
  final pedidos = <String>[];

  @override
  Future<BitacoraReportes> obtener({bool refrescar = false}) async => BitacoraReportes.fromJson(_json);

  @override
  Future<PedidoTableau> actualizarEnTableau(String tarea, {required String titulo}) async {
    pedidos.add(tarea);
    return const PedidoTableau(nombre: "Ventas diarias", pedido: "10:16", mensaje: "ok");
  }
}

Future<_ServicioFalso> _abrir(WidgetTester tester, {required bool esAdmin}) async {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final servicio = _ServicioFalso();
  await tester.pumpWidget(MaterialApp(home: BitacoraReportesScreen(servicio: servicio, esAdmin: esAdmin)));
  await tester.pump();
  await tester.tap(find.text("Ventas diarias"));
  await tester.pump();
  return servicio;
}

void main() {
  test("BitacoraReportes lee los reportes y contadores como los manda OP_PROD", () {
    final d = BitacoraReportes.fromJson(_json);
    expect((d.total, d.cuenta("error"), d.cuenta("ok"), d.vistoA, d.errorTableau), (2, 1, 1, "10:15", null));
    final ventas = d.reportes.first;
    expect((ventas.actualizable, ventas.convieneActualizar, ventas.tipoLegible), (true, true, "Libro"));
    expect(ventas.horasTxt, "Programado 09:30 · falló 09:42");
    final churn = d.reportes[1];
    expect((churn.actualizable, churn.tablas.single.nombre, churn.tablas.single.enBitacora),
        (false, "silver.fact_churn/GSCLTE", true));
    expect(churn.horasTxt, "Programado 08:00 · terminó 08:05");
  });

  test("BitacoraReportes aguanta una respuesta vacía", () {
    final d = BitacoraReportes.fromJson(const {});
    expect(d.reportes, isEmpty);
    expect((d.total, d.vistoA, d.errorTableau), (0, null, null));
  });

  testWidgets("cualquier usuario ve cómo va cada reporte, sin el botón de actualizar", (tester) async {
    await _abrir(tester, esAdmin: false);
    expect(find.text("Ventas diarias"), findsOneWidget);
    expect(find.text("Churn"), findsOneWidget);
    expect(find.text("Error"), findsWidgets);
    expect(find.text("Actualizar en Tableau ahora"), findsNothing);
  });

  testWidgets("un administrador puede pedir a Tableau que actualice el reporte", (tester) async {
    final servicio = await _abrir(tester, esAdmin: true);
    await tester.tap(find.text("Actualizar en Tableau ahora"));
    await tester.pumpAndSettle();
    expect(find.text("¿Actualizar en Tableau ahora?"), findsOneWidget);
    await tester.tap(find.text("Actualizar"));
    await tester.pump();
    await tester.pump();
    expect(servicio.pedidos, ["aaaa-1111"]);
    expect(find.textContaining("Pedido a Tableau a las 10:16"), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // la relectura programada tras el pedido
  });
}
