import "../models/dag_airflow.dart";
import "comandos_service.dart";

/// Monitor Airflow a traves de la cola de comandos: OP_PROD devuelve lo mismo
/// que pinta /airflow en la web (sin los DAGs que Airflow ya no carga).
class AirflowService {
  AirflowService({ComandosService? comandos}) : _comandos = comandos ?? ComandosService();

  final ComandosService _comandos;

  /// Lo puede pedir cualquier usuario. Con [refrescar] OP vuelve a
  /// preguntarle al Airflow en vez de usar su caché.
  Future<MonitorAirflowDatos> obtener({bool refrescar = false}) async {
    final r = await _comandos.ejecutar("airflow.resumen", payload: refrescar ? const {"refrescar": true} : const {});
    return MonitorAirflowDatos.fromJson(r.resultado);
  }
}
