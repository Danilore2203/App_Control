import "../models/reporte_tableau.dart";
import "comandos_service.dart";

/// Bitácora de reportes (reportes de Tableau que se siguen hoy) a traves de la
/// cola de comandos: OP_PROD arma el mismo estado que /bitacora-reportes en la
/// web y, para «Actualizar ahora», le pide a Tableau correr la tarea.
class BitacoraReportesService {
  BitacoraReportesService({ComandosService? comandos}) : _comandos = comandos ?? ComandosService();

  final ComandosService _comandos;

  /// Lo puede pedir cualquier usuario. OP lo guarda 1 minuto; con
  /// [refrescar] vuelve a preguntarle a Tableau.
  Future<BitacoraReportes> obtener({bool refrescar = false}) async {
    final r = await _comandos.ejecutar(
      "bitacora_reportes.resumen",
      payload: refrescar ? const {"refrescar": true} : const {},
    );
    return BitacoraReportes.fromJson(r.resultado);
  }

  /// Solo administradores (el backend lo exige). Tableau encola el trabajo y
  /// responde enseguida; el avance se ve en la barra flotante con [titulo].
  Future<PedidoTableau> actualizarEnTableau(String tarea, {required String titulo}) async {
    final r = await _comandos.ejecutar("bitacora_reportes.ejecutar", payload: {"tarea": tarea}, titulo: titulo);
    return PedidoTableau.fromJson(r.resultado);
  }
}
