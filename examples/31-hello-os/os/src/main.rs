// hello-os: the smallest "operating system" vz can boot.
//
// A UEFI application: the VM's firmware loads it from \EFI\BOOT\BOOTAA64.EFI
// on the boot disk and calls efi_main. It prints "hi" on the serial console
// (`vz node console`) and on the screen (`vz node display`), then
// echoes what you type in the display window, forever.
//
// The firmware's text output only reaches the screen, so the serial console
// gets a tiny driver of its own: it finds the virtio console on the PCI bus,
// sets up one transmit queue and sends bytes through it.
//
// No crates and no allocator: only the UEFI tables and calls used below.

#![no_std]
#![no_main]

use core::ffi::c_void;
use core::panic::PanicInfo;
use core::ptr::{read_volatile, write_volatile};
use core::sync::atomic::{Ordering, fence};

type Handle = *mut c_void;
type Event = *mut c_void;
type Status = usize;

#[repr(C)]
struct Guid(u32, u16, u16, [u8; 8]);

/// EFI_PCI_IO_PROTOCOL
const PCI_IO: Guid = Guid(0x4cf5_b200, 0x68b8, 0x4ca5, [0x9e, 0xec, 0xb2, 0x3e, 0x3f, 0x50, 0x02, 0x9a]);

#[repr(C)]
struct TableHeader {
    signature: u64,
    revision: u32,
    header_size: u32,
    crc32: u32,
    reserved: u32,
}

#[repr(C)]
struct InputKey {
    scan_code: u16,
    unicode_char: u16,
}

/// EFI_SIMPLE_TEXT_INPUT_PROTOCOL
#[repr(C)]
struct TextInput {
    reset: extern "efiapi" fn(*mut TextInput, bool) -> Status,
    read_key_stroke: extern "efiapi" fn(*mut TextInput, *mut InputKey) -> Status,
    wait_for_key: Event,
}

/// EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL, up to the one call used here.
#[repr(C)]
struct TextOutput {
    reset: extern "efiapi" fn(*mut TextOutput, bool) -> Status,
    output_string: extern "efiapi" fn(*mut TextOutput, *const u16) -> Status,
}

/// EFI_BOOT_SERVICES: the header, then 44 function pointers in spec order.
#[repr(C)]
struct BootServices {
    header: TableHeader,
    functions: [usize; 44],
}

const WAIT_FOR_EVENT: usize = 9;
const HANDLE_PROTOCOL: usize = 16;
const STALL: usize = 28;
const SET_WATCHDOG_TIMER: usize = 29;
const LOCATE_HANDLE_BUFFER: usize = 36;

/// EFI_SYSTEM_TABLE, up to BootServices.
#[repr(C)]
struct SystemTable {
    header: TableHeader,
    firmware_vendor: *const u16,
    firmware_revision: u32,
    console_in_handle: Handle,
    con_in: *mut TextInput,
    console_out_handle: Handle,
    con_out: *mut TextOutput,
    standard_error_handle: Handle,
    std_err: *mut TextOutput,
    runtime_services: *mut c_void,
    boot_services: *mut BootServices,
}

/// EFI_PCI_IO_PROTOCOL: 18 function pointers in spec order.
#[repr(C)]
struct PciIo {
    functions: [usize; 18],
}

const MEM_READ: usize = 2;
const MEM_WRITE: usize = 3;
const PCI_READ: usize = 6;
const MAP: usize = 9;
const ALLOCATE_BUFFER: usize = 11;
const ATTRIBUTES: usize = 15;

type ConfigRead = extern "efiapi" fn(*mut PciIo, u32, u32, usize, *mut c_void) -> Status;
type BarAccess = extern "efiapi" fn(*mut PciIo, u32, u8, u64, usize, *mut c_void) -> Status;
type Map = extern "efiapi" fn(*mut PciIo, u32, *mut c_void, *mut usize, *mut u64, *mut *mut c_void) -> Status;
type AllocateBuffer = extern "efiapi" fn(*mut PciIo, u32, u32, usize, *mut *mut c_void, u64) -> Status;
type Attributes = extern "efiapi" fn(*mut PciIo, u32, u64, *mut u64) -> Status;

/// Boot services by index. The table is fixed by the UEFI spec.
struct Boot(*const BootServices);

impl Boot {
    fn function<T>(&self, index: usize) -> T {
        unsafe { core::mem::transmute_copy(&(*self.0).functions[index]) }
    }

    fn stall(&self, microseconds: usize) {
        let stall: extern "efiapi" fn(usize) -> Status = self.function(STALL);
        stall(microseconds);
    }
}

/// One PCI device, through the firmware's EFI_PCI_IO_PROTOCOL.
struct Pci(*mut PciIo);

impl Pci {
    fn function<T>(&self, index: usize) -> T {
        unsafe { core::mem::transmute_copy(&(*self.0).functions[index]) }
    }

    fn config<T: Default>(&self, offset: u32) -> T {
        let read: ConfigRead = self.function(PCI_READ);
        let mut value = T::default();
        read(self.0, width::<T>(), offset, 1, &mut value as *mut T as *mut c_void);
        value
    }

    fn read<T: Default>(&self, bar: u8, offset: u64) -> T {
        let read: BarAccess = self.function(MEM_READ);
        let mut value = T::default();
        read(self.0, width::<T>(), bar, offset, 1, &mut value as *mut T as *mut c_void);
        value
    }

    fn write<T>(&self, bar: u8, offset: u64, mut value: T) {
        let write: BarAccess = self.function(MEM_WRITE);
        write(self.0, width::<T>(), bar, offset, 1, &mut value as *mut T as *mut c_void);
    }
}

/// EFI_PCI_IO_PROTOCOL_WIDTH for an access of this size.
fn width<T>() -> u32 {
    match core::mem::size_of::<T>() {
        1 => 0,
        2 => 1,
        4 => 2,
        _ => 3,
    }
}

// Virtio over PCI (virtio 1.x, "modern" devices).
const VIRTIO_VENDOR: u16 = 0x1af4;
const CONSOLE_DEVICE: u16 = 0x1043;
const TRANSMIT_QUEUE: u16 = 1; // port 0: queue 0 receives, queue 1 transmits
const QUEUE_SIZE: u16 = 16;

// Offsets in the common configuration structure.
const DEVICE_FEATURE_SELECT: u64 = 0x00;
const DEVICE_FEATURE: u64 = 0x04;
const DRIVER_FEATURE_SELECT: u64 = 0x08;
const DRIVER_FEATURE: u64 = 0x0c;
const MSIX_CONFIG: u64 = 0x10;
const DEVICE_STATUS: u64 = 0x14;
const QUEUE_SELECT: u64 = 0x16;
const QUEUE_SIZE_REGISTER: u64 = 0x18;
const QUEUE_MSIX_VECTOR: u64 = 0x1a;
const QUEUE_ENABLE: u64 = 0x1c;
const QUEUE_NOTIFY_OFF: u64 = 0x1e;
const QUEUE_DESC: u64 = 0x20;
const QUEUE_DRIVER: u64 = 0x28;
const QUEUE_DEVICE: u64 = 0x30;

// Device status bits.
const ACKNOWLEDGE: u8 = 1;
const DRIVER: u8 = 2;
const DRIVER_OK: u8 = 4;
const FEATURES_OK: u8 = 8;

// Layout of the one page that holds the transmit queue and its data.
const AVAIL: usize = 256;
const USED: usize = 512;
const DATA: usize = 1024;
const DATA_SIZE: usize = 3072;

/// The serial console: a virtio console with one transmit queue.
struct Serial {
    pci: Pci,
    notify: (u8, u64),
    host: *mut u8,
    device: u64,
    size: u16,
    next: u16,
}

impl Serial {
    /// Finds the virtio console on the PCI bus and makes it ready to send.
    fn find(boot: &Boot) -> Option<Serial> {
        let locate: extern "efiapi" fn(u32, *const Guid, *const c_void, *mut usize, *mut *mut Handle) -> Status =
            boot.function(LOCATE_HANDLE_BUFFER);
        let handle_protocol: extern "efiapi" fn(Handle, *const Guid, *mut *mut c_void) -> Status =
            boot.function(HANDLE_PROTOCOL);

        let mut count = 0;
        let mut handles: *mut Handle = core::ptr::null_mut();
        if locate(2, &PCI_IO, core::ptr::null(), &mut count, &mut handles) != 0 {
            return None;
        }
        for i in 0..count {
            let mut interface: *mut c_void = core::ptr::null_mut();
            if handle_protocol(unsafe { *handles.add(i) }, &PCI_IO, &mut interface) != 0 {
                continue;
            }
            let pci = Pci(interface as *mut PciIo);
            if pci.config::<u16>(0x00) == VIRTIO_VENDOR && pci.config::<u16>(0x02) == CONSOLE_DEVICE {
                return Serial::start(pci, boot);
            }
        }
        None
    }

    fn start(pci: Pci, boot: &Boot) -> Option<Serial> {
        // Memory decoding and bus mastering (DMA) on.
        let attributes: Attributes = pci.function(ATTRIBUTES);
        attributes(pci.0, 2, 0x0200 | 0x0400, core::ptr::null_mut());

        // Walk the capability list for the common and notify structures.
        let mut common = None;
        let mut notify = None;
        let mut capability = pci.config::<u8>(0x34) as u32;
        while capability != 0 {
            if pci.config::<u8>(capability) == 0x09 {
                let kind = pci.config::<u8>(capability + 3);
                let bar = pci.config::<u8>(capability + 4);
                let offset = pci.config::<u32>(capability + 8) as u64;
                match kind {
                    1 => common = Some((bar, offset)),
                    2 => notify = Some((bar, offset, pci.config::<u32>(capability + 16) as u64)),
                    _ => {}
                }
            }
            capability = pci.config::<u8>(capability + 1) as u32;
        }
        let common = common?;
        let (notify_bar, notify_offset, multiplier) = notify?;

        // Reset, then acknowledge the device and accept VIRTIO_F_VERSION_1 only.
        pci.write(common.0, common.1 + DEVICE_STATUS, 0u8);
        while pci.read::<u8>(common.0, common.1 + DEVICE_STATUS) != 0 {
            boot.stall(10);
        }
        let status = ACKNOWLEDGE | DRIVER;
        pci.write(common.0, common.1 + DEVICE_STATUS, status);
        pci.write(common.0, common.1 + DEVICE_FEATURE_SELECT, 1u32);
        if pci.read::<u32>(common.0, common.1 + DEVICE_FEATURE) & 1 == 0 {
            return None;
        }
        pci.write(common.0, common.1 + DRIVER_FEATURE_SELECT, 1u32);
        pci.write(common.0, common.1 + DRIVER_FEATURE, 1u32);
        pci.write(common.0, common.1 + DRIVER_FEATURE_SELECT, 0u32);
        pci.write(common.0, common.1 + DRIVER_FEATURE, 0u32);
        pci.write(common.0, common.1 + DEVICE_STATUS, status | FEATURES_OK);
        if pci.read::<u8>(common.0, common.1 + DEVICE_STATUS) & FEATURES_OK == 0 {
            return None;
        }

        // One page, shared with the device, for the queue and the bytes to send.
        let allocate: AllocateBuffer = pci.function(ALLOCATE_BUFFER);
        let map: Map = pci.function(MAP);
        let mut host: *mut c_void = core::ptr::null_mut();
        if allocate(pci.0, 0, 4, 1, &mut host, 0) != 0 {
            return None;
        }
        unsafe { core::ptr::write_bytes(host as *mut u8, 0, 4096) };
        let mut bytes = 4096usize;
        let mut device = 0u64;
        let mut mapping: *mut c_void = core::ptr::null_mut();
        if map(pci.0, 2, host, &mut bytes, &mut device, &mut mapping) != 0 {
            return None;
        }

        // The transmit queue: no interrupts, it is polled.
        pci.write(common.0, common.1 + MSIX_CONFIG, 0xffffu16);
        pci.write(common.0, common.1 + QUEUE_SELECT, TRANSMIT_QUEUE);
        let size = pci.read::<u16>(common.0, common.1 + QUEUE_SIZE_REGISTER).min(QUEUE_SIZE);
        if size == 0 {
            return None;
        }
        pci.write(common.0, common.1 + QUEUE_SIZE_REGISTER, size);
        pci.write(common.0, common.1 + QUEUE_MSIX_VECTOR, 0xffffu16);
        for (register, address) in [(QUEUE_DESC, device), (QUEUE_DRIVER, device + AVAIL as u64), (QUEUE_DEVICE, device + USED as u64)] {
            pci.write(common.0, common.1 + register, address as u32);
            pci.write(common.0, common.1 + register + 4, (address >> 32) as u32);
        }
        let notify_off = pci.read::<u16>(common.0, common.1 + QUEUE_NOTIFY_OFF) as u64;
        pci.write(common.0, common.1 + QUEUE_ENABLE, 1u16);
        pci.write(common.0, common.1 + DEVICE_STATUS, status | FEATURES_OK | DRIVER_OK);

        Some(Serial {
            pci,
            notify: (notify_bar, notify_offset + notify_off * multiplier),
            host: host as *mut u8,
            device,
            size,
            next: 0,
        })
    }

    /// Sends bytes and waits until the device has taken them.
    fn send(&mut self, bytes: &[u8], boot: &Boot) {
        let length = bytes.len().min(DATA_SIZE);
        unsafe {
            core::ptr::copy_nonoverlapping(bytes.as_ptr(), self.host.add(DATA), length);
            // Descriptor 0: address, length, flags, next.
            write_volatile(self.host as *mut u64, self.device + DATA as u64);
            write_volatile(self.host.add(8) as *mut u32, length as u32);
            write_volatile(self.host.add(12) as *mut u16, 0);
            // Offer descriptor 0 in the available ring, then publish the new index.
            let slot = AVAIL + 4 + 2 * (self.next % self.size) as usize;
            write_volatile(self.host.add(slot) as *mut u16, 0);
            fence(Ordering::SeqCst);
            self.next = self.next.wrapping_add(1);
            write_volatile(self.host.add(AVAIL + 2) as *mut u16, self.next);
            fence(Ordering::SeqCst);
        }
        self.pci.write(self.notify.0, self.notify.1, TRANSMIT_QUEUE);
        for _ in 0..100_000 {
            if unsafe { read_volatile(self.host.add(USED + 2) as *const u16) } == self.next {
                return;
            }
            boot.stall(10);
        }
    }
}

/// Writes ASCII text to the screen and, when there is one, the serial console.
fn print(out: *mut TextOutput, serial: &mut Option<Serial>, boot: &Boot, text: &str) {
    let mut buffer = [0u16; 65];
    let mut length = 0;
    for byte in text.bytes() {
        buffer[length] = byte as u16;
        length += 1;
        if length == buffer.len() - 1 {
            buffer[length] = 0;
            unsafe { ((*out).output_string)(out, buffer.as_ptr()) };
            length = 0;
        }
    }
    buffer[length] = 0;
    unsafe { ((*out).output_string)(out, buffer.as_ptr()) };
    if let Some(serial) = serial {
        serial.send(text.as_bytes(), boot);
    }
}

#[unsafe(no_mangle)]
extern "efiapi" fn efi_main(_image: Handle, system: *const SystemTable) -> Status {
    let system = unsafe { &*system };
    let boot = Boot(system.boot_services);
    let out = system.con_out;
    let input = system.con_in;

    // The firmware resets the machine 5 minutes after starting a boot
    // program unless the program turns this watchdog off.
    let set_watchdog: extern "efiapi" fn(usize, u64, usize, *const u16) -> Status = boot.function(SET_WATCHDOG_TIMER);
    set_watchdog(0, 0, 0, core::ptr::null());

    let mut serial = Serial::find(&boot);
    print(out, &mut serial, &boot, "hi\r\n");

    // Echo every key typed in the display window until the VM is stopped.
    let wait: extern "efiapi" fn(usize, *const Event, *mut usize) -> Status = boot.function(WAIT_FOR_EVENT);
    let events = [unsafe { (*input).wait_for_key }];
    loop {
        let mut index = 0;
        wait(1, events.as_ptr(), &mut index);
        let mut key = InputKey { scan_code: 0, unicode_char: 0 };
        if unsafe { ((*input).read_key_stroke)(input, &mut key) } != 0 {
            continue;
        }
        match key.unicode_char {
            0x0d => print(out, &mut serial, &boot, "\r\n"),
            0x08 => print(out, &mut serial, &boot, "\x08 \x08"),
            c @ 0x20..=0x7e => {
                let text = [c as u8];
                print(out, &mut serial, &boot, core::str::from_utf8(&text).unwrap_or("?"));
            }
            _ => {}
        }
    }
}

#[panic_handler]
fn panic(_info: &PanicInfo) -> ! {
    loop {}
}
