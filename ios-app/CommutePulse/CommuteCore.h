#ifndef COMMUTE_CORE_H
#define COMMUTE_CORE_H

#include <stddef.h>
#include <stdint.h>

void commute_free_string(char *ptr);
char *commute_get_schedule_json(size_t mode_index);
char *commute_get_stop_schedule_json(const char *stop_query, size_t armada_idx);
char *commute_get_fleet_widget_json(size_t max_vehicles);
char *commute_recommend_routes_json(const char *from, const char *to, const char *priority);
char *commute_get_combined_json(size_t mode_index, const char *from, const char *to, const char *storage_path);
char *commute_record_cost_json(
    const char *storage_path,
    const char *from_name,
    const char *to_name,
    const char *operator_code,
    const char *route_summary,
    uint32_t fare_idr,
    uint32_t duration_min,
    double distance_km
);
char *commute_get_cost_summary_json(const char *storage_path);
char *commute_search_stations_json(const char *query);
char *commute_get_station_schedule_json(const char *station_query);
char *commute_get_vehicles_json(void);

#endif
