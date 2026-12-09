import errno
from pathlib import Path
import socket
import ssl
import sys
import unittest
from urllib.error import URLError

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'backend'))
from receipt_poller import poll_receipt, transient_read


class Status(Exception):
    def __init__(self, status): self.status = status


class Clock:
    def __init__(self): self.t, self.delays = 0, []
    def sleep(self,n): self.t += n; self.delays.append(n)


class PollTest(unittest.TestCase):
    def simulate(self, *rows, deadline=8, resume=False):
        self.n, self.signals, self.c = 0, [], Clock()
        def read(left):
            self.assertGreater(left,0)
            step = rows[min(self.n,len(rows)-1)]; self.n += 1
            if isinstance(step,Exception): raise step
            return step
        return poll_receipt(read, lambda r: r, self.signals.append, deadline=deadline,
                            is_auth_error=lambda e:False, allow_progress=not resume,
                            clock=lambda:self.c.t, sleep=self.c.sleep)

    def test_success_after_transient_reads(self):
        self.assertEqual(self.simulate(URLError(ConnectionResetError()), Status(503),
                                       [('reply','ok')]), {'state':'reply','reply':'ok'})
        self.assertEqual(self.c.delays,[1,2])

    def test_progress_delivered_once_and_final_wins(self):
        self.assertEqual(self.simulate([('progress','waiting')], [('progress','waiting')],
                                       [('progress','wait'),('reply','ok')])['state'],'reply')
        self.assertEqual(self.signals,[{'state':'progress','reply':'waiting'}])

    def test_resume_waits_for_later_reply_and_suppresses_progress(self):
        self.assertEqual(self.simulate([], [('progress','waiting')],[('reply','done')],resume=True)['state'],'reply')
        self.assertEqual(self.signals,[]); self.assertEqual(self.n,3)

    def test_failed_observation_is_not_absent_receipt(self):
        self.assertEqual(self.simulate(Status(504),deadline=30)['state'],'read_unavailable')
        self.assertEqual(self.n,4); self.assertEqual(self.c.delays,[1,2,4])

    def test_exhausted_clock_no_busy_poll(self):
        self.assertEqual(self.simulate([],deadline=3)['state'],'timeout')
        self.assertEqual(self.c.t,3); self.assertEqual(self.n,3)

    def test_no_auth_denied_rate_or_policy_retry(self):
        for err,want in [(Status(401),'auth_needed'),(Status(403),'read_unavailable'),
                         (Status(429),'rate_limited'),(ValueError('bad'),'read_unavailable'),
                         (URLError(ssl.SSLError()),'read_unavailable')]:
            self.assertEqual(self.simulate(err)['state'],want); self.assertEqual(self.n,1)

    def test_no_retry_for_malformed_payload(self):
        self.assertEqual(self.simulate({"not":"a list"})['state'],'read_unavailable')
        self.assertEqual(self.n,1)

    def test_one_retry_budget_for_entire_turn(self):
        x=ConnectionError()
        self.assertEqual(self.simulate(x,[],x,[],x,[],x,[],[('reply','late')],deadline=60)['state'],'read_unavailable')
        self.assertEqual(self.n,7)

    def test_wrapped_network_errors_and_denials(self):
        for reason,want in [(socket.gaierror(socket.EAI_AGAIN,'again'), True),
                            (socket.gaierror(socket.EAI_NONAME,'unknown'), False),
                            (OSError(errno.ENETUNREACH,'offline'),True)]:
            outer=Status(None); outer.__cause__=URLError(reason)
            self.assertEqual(transient_read(outer),want)
        err=Status(403); err.__cause__=TimeoutError()
        self.assertFalse(transient_read(err))


if __name__=='__main__': unittest.main()
