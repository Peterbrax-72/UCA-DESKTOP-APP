#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

use tauri::{AppHandle, Manager, RunEvent};

/// The Python backend process, kept so it can be stopped when the window closes.
struct Backend(Mutex<Option<Child>>);

fn free_port() -> std::io::Result<u16> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    Ok(listener.local_addr()?.port())
}

fn server_exe_name() -> &'static str {
    if cfg!(windows) {
        "uca-server.exe"
    } else {
        "uca-server"
    }
}

/// Look for the bundled backend in every place the installer or the MSIX layout can put it.
fn find_server(app: &AppHandle) -> Option<PathBuf> {
    let mut bases: Vec<PathBuf> = Vec::new();
    if let Ok(dir) = app.path().resource_dir() {
        bases.push(dir.clone());
        bases.push(dir.join("resources"));
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            bases.push(parent.to_path_buf());
            bases.push(parent.join("resources"));
        }
    }
    let mut candidates: Vec<PathBuf> = bases
        .into_iter()
        .map(|b| b.join("server").join(server_exe_name()))
        .collect();
    // `tauri dev` from the repo root
    candidates.push(PathBuf::from("backend/dist/uca-server").join(server_exe_name()));
    candidates.push(PathBuf::from("../backend/dist/uca-server").join(server_exe_name()));
    candidates.into_iter().find(|c| c.is_file())
}

fn start_backend(exe: &PathBuf, port: u16, data_dir: &PathBuf) -> std::io::Result<Child> {
    let mut cmd = Command::new(exe);
    cmd.env("UCA_PORT", port.to_string())
        .env("UCA_LOCAL_DB", data_dir.join("local_catalogue.json"))
        .env("UCA_PARENT_PID", std::process::id().to_string())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if let Some(dir) = exe.parent() {
        cmd.current_dir(dir);
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW: no black console window
    }
    cmd.spawn()
}

fn backend_ready(port: u16) -> bool {
    let addr: SocketAddr = match format!("127.0.0.1:{}", port).parse() {
        Ok(a) => a,
        Err(_) => return false,
    };
    let mut stream = match TcpStream::connect_timeout(&addr, Duration::from_millis(400)) {
        Ok(s) => s,
        Err(_) => return false,
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(1500)));
    if stream
        .write_all(b"GET /health HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n")
        .is_err()
    {
        return false;
    }
    let mut reply = String::new();
    let _ = stream.read_to_string(&mut reply);
    reply.starts_with("HTTP/1.0 200") || reply.starts_with("HTTP/1.1 200")
}

fn launch(app: &AppHandle) -> Result<u16, String> {
    let exe = find_server(app).ok_or_else(|| {
        "The cataloguing engine (uca-server) was not found in the installation. Reinstall the app.".to_string()
    })?;

    let data_dir = app
        .path()
        .app_data_dir()
        .map_err(|e| format!("Could not locate the data folder: {e}"))?;
    std::fs::create_dir_all(&data_dir).map_err(|e| {
        format!(
            "Could not create the data folder {}: {e}",
            data_dir.display()
        )
    })?;

    let port = free_port().map_err(|e| format!("No free local port: {e}"))?;
    let child = start_backend(&exe, port, &data_dir)
        .map_err(|e| format!("Could not start the cataloguing engine: {e}"))?;
    *app.state::<Backend>().0.lock().unwrap() = Some(child);

    let started = Instant::now();
    while started.elapsed() < Duration::from_secs(45) {
        if backend_ready(port) {
            return Ok(port);
        }
        // Stop waiting if the engine already crashed.
        if let Some(child) = app.state::<Backend>().0.lock().unwrap().as_mut() {
            if let Ok(Some(status)) = child.try_wait() {
                return Err(format!(
                    "The cataloguing engine stopped immediately ({status})."
                ));
            }
        }
        thread::sleep(Duration::from_millis(250));
    }
    Err("The cataloguing engine did not respond within 45 seconds.".to_string())
}

fn js_string(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => {}
            c if (c as u32) < 0x20 => out.push(' '),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn stop_backend(app: &AppHandle) {
    if let Some(mut child) = app.state::<Backend>().0.lock().unwrap().take() {
        let _ = child.kill();
        let _ = child.wait();
    }
}

fn main() {
    let app = tauri::Builder::default()
        .manage(Backend(Mutex::new(None)))
        .setup(|app| {
            let handle = app.handle().clone();
            let window = app
                .get_webview_window("main")
                .ok_or("main window is missing")?;
            thread::spawn(move || {
                let result = launch(&handle);
                thread::sleep(Duration::from_millis(500)); // let the splash page finish loading
                match result {
                    Ok(port) => {
                        let _ = window.eval(&format!(
                            "window.location.replace('http://127.0.0.1:{port}/')"
                        ));
                    }
                    Err(message) => {
                        let _ = window.eval(&format!(
                            "window.__ucaFail && window.__ucaFail({})",
                            js_string(&message)
                        ));
                    }
                }
            });
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building the application");

    app.run(|handle, event| {
        if let RunEvent::Exit = event {
            stop_backend(handle);
        }
    });
}
