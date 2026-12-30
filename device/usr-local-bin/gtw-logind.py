#!/usr/bin/env python3
# Minimal org.freedesktop.login1 provider so XFCE's Leave dialog / action buttons
# (logout, restart, shut down, lock) actually work without systemd as PID 1.
import os, sys, time, subprocess, threading, dbus, dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

POWER = '/usr/local/bin/gtowifi-power'

def do_power(mode):
    def run():
        time.sleep(0.8)
        subprocess.call([POWER, mode])
    threading.Thread(target=run, daemon=True).start()

class Manager(dbus.service.Object):
    def __init__(self, bus):
        super(Manager, self).__init__(bus, '/org/freedesktop/login1')

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanPowerOff(self):
        return 'yes'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanReboot(self):
        return 'yes'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanHalt(self):
        return 'yes'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanSuspend(self):
        return 'no'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanHibernate(self):
        return 'no'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='s')
    def CanHybridSleep(self):
        return 'no'

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='b', out_signature='')
    def PowerOff(self, interactive):
        do_power('off')

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='b', out_signature='')
    def Reboot(self, interactive):
        do_power('restart')

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='b', out_signature='')
    def Halt(self, interactive):
        do_power('off')

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='bb', out_signature='')
    def Suspend(self, interactive, delay_ok):
        pass

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='bb', out_signature='')
    def Hibernate(self, interactive, delay_ok):
        pass

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='ssss', out_signature='h')
    def Inhibit(self, what, who, why, mode):
        r, w = os.pipe()
        os.set_inheritable(r, True)
        return dbus.types.UnixFd(r)

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='a(susso)')
    def ListSessions(self):
        return []

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='', out_signature='a(so)')
    def ListSeats(self):
        return []

    @dbus.service.method('org.freedesktop.login1.Manager', in_signature='s', out_signature='o')
    def GetSession(self, sid):
        return dbus.ObjectPath('/org/freedesktop/login1/session/' + sid)

    @dbus.service.signal('org.freedesktop.login1.Manager', signature='')
    def PrepareForShutdown(self):
        pass

    # Properties
    @dbus.service.method('org.freedesktop.DBus.Properties', in_signature='ss', out_signature='v')
    def Get(self, iface, prop):
        if prop == 'BlockInhibited':
            return dbus.String('')
        if prop == 'PreparingForShutdown':
            return dbus.Boolean(False)
        if prop in ('NAvailable', 'NInhibitors'):
            return dbus.UInt32(0)
        return dbus.String('')

    @dbus.service.method('org.freedesktop.DBus.Properties', in_signature='s', out_signature='a{sv}')
    def GetAll(self, iface):
        return {
            'BlockInhibited': dbus.String(''),
            'PreparingForShutdown': dbus.Boolean(False),
            'PreparingForSleep': dbus.Boolean(False),
            'NAvailable': dbus.UInt32(0),
            'NInhibitors': dbus.UInt32(0),
        }

if __name__ == '__main__':
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    last = None
    while True:
        try:
            bus = dbus.SystemBus()
            name = dbus.service.BusName('org.freedesktop.login1', bus)
            mgr = Manager(bus)
            print('gtw-logind: serving org.freedesktop.login1')
            GLib.MainLoop().run()
        except Exception as exc:
            print('gtw-logind: %s' % exc, flush=True)
            time.sleep(2)
