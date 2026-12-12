//! Compute device choice for tasks that can run on a GPU.
//!
//! Desktop builds bundle `segul-gpu` (wgpu: Metal, Vulkan, DirectX 12). Tree
//! inference, tree distance, and alignment distance use the GPU in auto mode
//! when the dataset is large enough; smaller jobs stay on the CPU. Tasks run on
//! the CPU by default because auto mode is often slower on integrated GPUs.

use std::sync::{Arc, OnceLock, RwLock};

use flutter_rust_bridge::frb;
use segul_core::compute::{ComputeBackend, CpuBackend, DevicePreference};

/// GPU support detected on this machine.
pub struct ComputeStatus {
    /// Whether this build includes GPU support.
    pub gpu_supported: bool,
    /// Whether a hardware GPU is ready to use.
    pub gpu_available: bool,
    /// GPU name, when available.
    pub gpu_name: Option<String>,
    /// GPU runtime backend, such as `wgpu`, when available.
    pub gpu_backend: Option<String>,
    /// Active preference: `auto` or `cpu`.
    pub device: String,
}

/// Set the compute device for later tasks: `auto` (GPU when it helps) or `cpu`.
pub fn set_compute_device(device: String) -> anyhow::Result<()> {
    let parsed: DevicePreference = device.parse().map_err(anyhow::Error::msg)?;
    if parsed == DevicePreference::Gpu {
        anyhow::bail!("Use 'auto' to run on the GPU.");
    }
    let mut guard = preference_lock()
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    *guard = parsed;
    Ok(())
}

/// Detect the GPU and report the active compute device.
pub fn compute_status() -> ComputeStatus {
    let device = current_preference().to_string();
    // A GPU that fails to open reports the CPU instead.
    match gpu::backend()
        .map(|backend| backend.device_info())
        .filter(|info| info.is_gpu)
    {
        Some(info) => ComputeStatus {
            gpu_supported: true,
            gpu_available: true,
            gpu_name: Some(info.name),
            gpu_backend: Some(info.backend),
            device,
        },
        None => ComputeStatus {
            gpu_supported: gpu::SUPPORTED,
            gpu_available: false,
            gpu_name: None,
            gpu_backend: None,
            device,
        },
    }
}

/// Compute backend for the next task, following the saved preference.
#[frb(ignore)]
pub(crate) fn current_compute_backend() -> Arc<dyn ComputeBackend> {
    if current_preference() == DevicePreference::Cpu {
        return Arc::new(CpuBackend);
    }
    gpu::backend().unwrap_or_else(|| Arc::new(CpuBackend))
}

fn current_preference() -> DevicePreference {
    *preference_lock()
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn preference_lock() -> &'static RwLock<DevicePreference> {
    static PREFERENCE: OnceLock<RwLock<DevicePreference>> = OnceLock::new();
    PREFERENCE.get_or_init(|| RwLock::new(DevicePreference::Cpu))
}

#[cfg(any(target_os = "macos", target_os = "windows", target_os = "linux"))]
mod gpu {
    use std::sync::{Arc, OnceLock};

    use segul_core::compute::ComputeBackend;
    use segul_gpu::{GpuConfig, GpuContext};

    pub(super) const SUPPORTED: bool = true;

    /// GPU context, opened once because device setup is slow.
    pub(super) fn backend() -> Option<Arc<dyn ComputeBackend>> {
        static CONTEXT: OnceLock<Option<Arc<GpuContext>>> = OnceLock::new();
        CONTEXT
            .get_or_init(|| match GpuContext::try_new(GpuConfig::default()) {
                Ok(ctx) => Some(Arc::new(ctx)),
                Err(err) => {
                    log::debug!("GPU unavailable ({err}); using CPU");
                    None
                }
            })
            .clone()
            .map(|ctx| ctx as Arc<dyn ComputeBackend>)
    }
}

#[cfg(not(any(target_os = "macos", target_os = "windows", target_os = "linux")))]
mod gpu {
    use std::sync::Arc;

    use segul_core::compute::ComputeBackend;

    pub(super) const SUPPORTED: bool = false;

    pub(super) fn backend() -> Option<Arc<dyn ComputeBackend>> {
        None
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn test_cpu_preference_uses_cpu() {
        set_compute_device(String::from("cpu")).unwrap();
        assert!(!current_compute_backend().device_info().is_gpu);
        assert_eq!(compute_status().device, "cpu");
        set_compute_device(String::from("auto")).unwrap();
        assert_eq!(compute_status().device, "auto");
    }

    #[test]
    fn test_rejects_unknown_device() {
        assert!(set_compute_device(String::from("tpu")).is_err());
        assert!(set_compute_device(String::from("gpu")).is_err());
    }
}
