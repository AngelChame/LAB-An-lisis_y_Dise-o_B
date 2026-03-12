# Práctica: Control de Asistencia de Empleados (Actividad B)

**Materia:** Base de Datos Avanzadas  
**Universidad:** Universidad Politécnica de Chiapas (UPChiapas) - Cuatrimestre 5  

Este repositorio contiene la solución a la **Actividad B** de la práctica de Laboratorio de Análisis y Diseño. El objetivo de este proyecto es implementar la lógica de negocio en la base de datos para un sistema de control de asistencia de empleados de una empresa mediana, calculando horas trabajadas, evitando entradas duplicadas y gestionando los cierres de jornada.

## 🛠️ Tecnologías y Requisitos Técnicos

*   **Motor de Base de Datos:** PostgreSQL 16 (basado en Alpine)
*   **Infraestructura:** Docker & Docker Compose
*   **Lenguaje de BD:** PL/pgSQL

## 📂 Estructura del Proyecto

*   `docker-compose.yml`: Archivo de configuración para levantar el contenedor de PostgreSQL con la base de datos `actividad_db` y el volumen montado hacia la carpeta `/scripts`.
*   `db/schema.sql`: Script proporcionado para la actividad que crea las tablas `departamentos`, `empleados` y `registros_asistencia`, además de insertar datos de prueba deliberadamente manipulados para probar todos los escenarios.
*   `db/solucion_actividad_b.sql`: Script que diseñé con las soluciones a los cuatro puntos solicitados en la práctica.

## 🚀 Cómo ejecutar y probar el proyecto

Para probar que las funciones y la base de datos están trabajando correctamente, sigue estos pasos:

1.  **Levantar la base de datos con Docker:**
    Abre tu terminal en la carpeta principal del proyecto y ejecuta:
    ```bash
    docker compose up -d
    ```
    *Esto levantará el contenedor `postgres_container` montando los scripts locales en la raíz.*

2.  **Cargar el esquema y los datos iniciales:**
    Ejecuta el script proporcionado por la materia para inicializar las tablas:
    ```bash
    docker exec -it postgres_container psql -U postgres -d actividad_db -f /scripts/schema.sql
    ```

3.  **Cargar mis soluciones:**
    Ejecuta el script donde programé las funciones, el procedimiento, la vista y el trigger:
    ```bash
    docker exec -it postgres_container psql -U postgres -d actividad_db -f /scripts/solucion_actividad_b.sql
    ```

## 📝 Resumen de lo Implementado

En el archivo `solucion_actividad_b.sql` vas a encontrar el desarrollo de cuatro lógicas críticas para el sistema de asistencias:

1.  **Función `fn_horas_trabajadas`:** 
    Calcula cuántas horas exactas trabajó un empleado específico en un mes y año determinado. Filtra solo los registros completos (entrada y salida) y extrae los segundos con `EXTRACT(EPOCH)` sumando el total y transformándolo a horas en formato decimal cerrado a dos lugares. Retorna 0 si no se encontró asistencia *(usando `COALESCE`)*.
    
2.  **Trigger `trg_validar_entrada` (Función `tf_validar_entrada`):** 
    Valida a nivel de inserción `BEFORE INSERT` si el empleado ya registró su entrada del día de hoy pero olvidó checar su salida (es decir, una salida en `NULL`). Se implementó con `EXISTS` para detener la primera lectura y optimizar el disparo, frenando la operación con un `RAISE EXCEPTION`.

3.  **Procedimiento Almacenado `sp_cerrar_dia`:**
    Fue diseñado para ser ejecutado como tarea masiva. Recorre los reportes del día de ayer que siguieron abiertos y les asigna su hora de salida oficial (`18:00:00`). Imprime un `NOTICE` en consola por empleado. 
    *Decisión técnica de rendimiento:* En lugar de ejecutar consultas tipo *N+1*, agrupé los datos aplicando un `JOIN` interior para traer el nombre del empleado. Asimismo, el procedimiento agrupa la transacción y emite un `COMMIT` general loteando los resultados en memoria, o por su parte un `ROLLBACK` en caso de que no haya habido registros afectados, manteniendo los recursos de base de datos libres.

4.  **Vista `v_ranking_asistencia`:**
    Calcula qué departamento tiene los empleados más puntuales o que más horas reportan. Utilicé una subconsulta inteligente llamada `CTE (Common Table Expression)` para extraer primero de base plana el promedio de horas de cada empleado independiente, y después en la vista matriz unir eso (`JOIN`) a todos los departamentos agrupando sus cantidades reales para un conteo y ordenarlo de más horas globales a menos. Usé un `COUNT(DISTINCT)` para estar prevenido de duplicados falsos en las sumatorias futuras.
