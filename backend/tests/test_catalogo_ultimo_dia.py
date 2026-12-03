"""Lo que salio del catalogo (p.ej. un DAG borrado de Airflow) deja de
mostrarse y de contarse: el estado actual sale solo del ultimo dia."""
from datetime import date, datetime, timedelta

from app import models
from app.routers.controles import listar_controles
from app.routers.tablas import listar_tablas
from app.services.poller import _estado_actual_procesos

HOY = date(2026, 12, 2)
AYER = HOY - timedelta(days=1)


def proceso(nombre, fecha, estado="OK", color="green", fuente="AIRFLOW"):
    ts = datetime.combine(fecha, datetime.min.time()) + timedelta(hours=8)
    return models.Control(nombre=nombre, fuente=fuente, estado=estado, color=color,
                          snapshot_fecha=fecha, snapshot_ts=ts, estado_ts=ts)


def tabla(nombre, fecha):
    ts = datetime.combine(fecha, datetime.min.time()) + timedelta(hours=8)
    return models.Tabla(nombre=nombre, fuente="PG_PROD", estado="OK", color="green", cantidad=1,
                        snapshot_fecha=fecha, snapshot_ts=ts, estado_ts=ts)


def test_un_dag_que_ya_no_viene_en_el_catalogo_no_se_muestra_ni_se_cuenta(db):
    db.add_all([
        proceso("dag_borrado", AYER, estado="ERROR", color="red"),  # hoy ya no vino
        proceso("dag_vivo", AYER, estado="ERROR", color="red"),
        proceso("dag_vivo", HOY),
    ])
    db.commit()

    assert [(c.nombre, c.estado) for c in listar_controles(db=db, usuario_actual=None)] == [("dag_vivo", "OK")]
    assert [(p.nombre, p.snapshot_fecha) for p in _estado_actual_procesos(db)] == [("dag_vivo", HOY)]


def test_antes_de_la_primera_carga_del_dia_se_sigue_viendo_lo_de_ayer(db):
    db.add_all([proceso("a", AYER), proceso("b", AYER, estado="ERROR", color="red")])
    db.commit()

    assert [c.nombre for c in listar_controles(db=db, usuario_actual=None)] == ["a", "b"]
    assert sorted(p.nombre for p in _estado_actual_procesos(db)) == ["a", "b"]


def test_catalogo_vacio_no_devuelve_nada(db):
    assert listar_controles(db=db, usuario_actual=None) == []
    assert listar_tablas(db=db, usuario_actual=None) == []
    assert _estado_actual_procesos(db) == []


def test_una_tabla_que_ya_no_viene_en_el_catalogo_no_se_muestra(db):
    db.add_all([tabla("dwh.borrada", AYER), tabla("dwh.viva", AYER), tabla("dwh.viva", HOY)])
    db.commit()

    assert [(t.nombre, t.snapshot_fecha) for t in listar_tablas(db=db, usuario_actual=None)] == [("dwh.viva", HOY)]
