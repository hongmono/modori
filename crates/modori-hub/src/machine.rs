//! How the computer that runs the hub is doing, for the app's hub status.
//! Only what any program of the user may read: no administrator rights and no
//! other tool. A reading that this computer does not give is null.
use super::*;
use std::time::Instant;
use sysinfo::{Components, Disks, MINIMUM_CPU_UPDATE_INTERVAL, System};

/// The CPU's use is what happened between two readings, so the last one stays.
static LAST: Mutex<Option<(System, Instant)>> = Mutex::new(None);
/// An older reading would tell the average of a long time instead of now.
const FRESH: Duration = Duration::from_secs(10);

/// Sensors on the processor itself: Apple's dies, Intel's cores and package, AMD's Tctl.
fn processor(label: &str) -> bool {
    let label = label.to_lowercase();
    ["tdie", "cpu", "core", "package", "tctl"]
        .iter()
        .any(|part| label.contains(part))
}
/// The mean of the sensors that say something believable, in °C.
fn mean(values: impl Iterator<Item = f32>) -> Option<f64> {
    let values: Vec<f64> = values
        .filter(|t| (1.0..130.).contains(t))
        .map(f64::from)
        .collect();
    (!values.is_empty()).then(|| (values.iter().sum::<f64>() / values.len() as f64).round())
}
/// Takes a moment: two readings of the CPU have to lie apart.
pub fn status(folder: &Path) -> Result<V> {
    let mut last = LAST.lock().map_err(|_| anyhow!("machine unavailable"))?;
    let (mut system, at) = match last.take() {
        Some((system, at)) => (system, Some(at.elapsed())),
        None => (System::new()?, None),
    };
    if at.is_none_or(|age| age >= FRESH) {
        system.refresh_cpu_usage();
        std::thread::sleep(MINIMUM_CPU_UPDATE_INTERVAL + Duration::from_millis(100));
    } else if at.is_some_and(|age| age < MINIMUM_CPU_UPDATE_INTERVAL) {
        std::thread::sleep(MINIMUM_CPU_UPDATE_INTERVAL);
    }
    system.refresh_cpu_usage();
    system.refresh_memory();
    let disks = Disks::new_with_refreshed_list().ok();
    let disk = disks
        .iter()
        .flatten()
        .filter(|d| folder.starts_with(d.mount_point()))
        .max_by_key(|d| d.mount_point().as_os_str().len())
        .map(|d| json!({"used":d.total_space().saturating_sub(d.available_space()),"total":d.total_space()}));
    let heat = Components::new_with_refreshed_list().ok();
    let heat = mean(
        heat.iter()
            .flatten()
            .filter(|c| processor(c.label()))
            .filter_map(|c| c.temperature()),
    );
    let started = System::boot_time()
        .ok()
        .and_then(|t| chrono::DateTime::from_timestamp(t as i64, 0))
        .map(|t| t.to_rfc3339_opts(SecondsFormat::Millis, true));
    let result = json!({
        "name":System::host_name().ok(),
        "os":System::long_os_version().ok(),
        "cpu":{
            "name":system.cpus().first().map(|c| c.brand().trim()).filter(|n| !n.is_empty()),
            "cores":system.cpus().len(),
            "percent":f64::from(system.global_cpu_usage()).clamp(0., 100.).round(),
        },
        "memory":{"used":system.used_memory(),"total":system.total_memory()},
        "disk":disk,
        "temperature":heat,
        "startedAt":started,
        "at":now(),
    });
    *last = Some((system, Instant::now()));
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn this_computer_tells_its_state() {
        let tmp = tempfile::tempdir().unwrap();
        for _ in 0..2 {
            let v = status(&tmp.path().canonicalize().unwrap()).unwrap();
            let percent = v["cpu"]["percent"].as_f64().unwrap();
            assert!((0.0..=100.).contains(&percent), "{v}");
            assert!(v["cpu"]["cores"].as_u64().unwrap() > 0);
            let (used, total) = (&v["memory"]["used"], &v["memory"]["total"]);
            assert!(used.as_u64().unwrap() > 0 && used.as_u64() <= total.as_u64());
        }
    }
    #[test]
    fn only_believable_sensors_of_the_processor_count() {
        for label in ["PMU tdie1", "coretemp Package id 0", "k10temp Tctl"] {
            assert!(processor(label), "{label}");
        }
        for label in ["NAND CH0 temp", "gas gauge battery", "nvme Composite"] {
            assert!(!processor(label), "{label}");
        }
        assert_eq!(mean([40., 50., -20., 0.].into_iter()), Some(45.));
        assert_eq!(mean([].into_iter()), None);
    }
}
