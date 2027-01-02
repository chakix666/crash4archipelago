"""The client on Archipelago's own CommonClient, against a small server: what a stand-in for it cannot show."""
import asyncio
import os
import tempfile
import unittest

import ModuleUpdate
ModuleUpdate.update_ran = True  # (never ask to install packages in a test)

from ..client import Crash4Context, bridge_loop  # noqa: E402


class TestClient(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name

    def context(self) -> Crash4Context:
        ctx = Crash4Context(None, None, self.root)
        ctx.seed_name, ctx.slot, ctx.team = "test", 1, 0
        return ctx

    async def test_death_link_goes_off_again(self) -> None:
        """One client, first a seed with DeathLink, then one without."""
        ctx = self.context()
        for on in (True, False):
            ctx.on_package("Connected", {"slot_data": {"death_link": on}})
            await asyncio.sleep(0.05)
            self.assertEqual("DeathLink" in ctx.tags, on)
        ctx.on_deathlink({"source": "somebody", "time": 1.0})
        self.assertEqual(ctx.state.deaths, 0)
        await ctx.shutdown()

    async def test_server_that_never_answers(self) -> None:
        """Changing the server while the old one never answers: no long wait, and status.txt goes on."""
        async def silent(reader, writer):
            await reader.read()
            writer.close()
        servers = [await asyncio.start_server(silent, "127.0.0.1", 0) for _ in range(2)]
        ports = [s.sockets[0].getsockname()[1] for s in servers]
        ctx = Crash4Context(None, None, self.root)
        loop = asyncio.create_task(bridge_loop(ctx))
        with self.assertLogs("Client") as logs:
            for port in ports:
                with open(os.path.join(self.root, "connect.txt"), "w") as f:
                    f.write(f"SERVER ws://Chaki:hunter2@127.0.0.1:{port}\nSLOT Chaki\nPASSWORD \n")
                await asyncio.sleep(1.5)
        self.assertEqual(ctx.server_address, f"ws://127.0.0.1:{ports[1]}")
        self.assertEqual((ctx.username, ctx.password), ("Chaki", "hunter2"))
        self.assertTrue(any(str(ports[1]) in line and "Connecting to" in line for line in logs.output), logs.output)
        self.assertNotIn("hunter2", "\n".join(logs.output))
        await ctx.stop_connecting()
        ctx.exit_event.set()
        await loop
        ctx.server_address = None
        await ctx.shutdown()
        for server in servers:
            server.close()

    async def test_password_needed_or_wrong(self) -> None:
        """Archipelago forgets a refused password before it asks for a new one: the game still says which it was."""
        from CommonClient import process_server_cmd
        for sent, words in ((None, "password needed"), ("typo", "wrong password")):
            ctx = Crash4Context(None, None, self.root)
            asked = asyncio.Event()

            async def console_input(asked=asked) -> str:
                asked.set()
                await asyncio.sleep(60)
            ctx.console_input = console_input
            ctx.username, ctx.password = "Chaki", sent
            await ctx.server_auth(False)
            refusal = asyncio.create_task(process_server_cmd(
                ctx, {"cmd": "ConnectionRefused", "errors": ["InvalidPassword"]}))
            await asyncio.wait_for(asked.wait(), 5)
            self.assertEqual(ctx.refused, words)
            refusal.cancel()
            await ctx.shutdown()
