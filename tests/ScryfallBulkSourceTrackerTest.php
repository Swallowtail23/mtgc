<?php

use MTG\Bulk\ScryfallBulkSourceTracker;
use PHPUnit\Framework\TestCase;

class ScryfallBulkSourceTrackerResultStub
{
    public function __construct(public int $num_rows)
    {
    }

    public function free(): void
    {
    }
}

class ScryfallBulkSourceTrackerDbStub
{
    /** @var array<int, array<int, mixed>> */
    public array $parameters = [];
    public string $error = '';

    public function execute_query(string $sql, array $parameters): ScryfallBulkSourceTrackerResultStub|bool
    {
        $this->parameters[] = $parameters;
        return new ScryfallBulkSourceTrackerResultStub(str_contains($sql, 'SELECT 1') ? 1 : 0);
    }
}

class ScryfallBulkSourceTrackerTest extends TestCase
{
    public function testTracksSuccessfulSnapshotAndUsesItForSkipChecks(): void
    {
        $path = tempnam(sys_get_temp_dir(), 'scryfall-source-');
        $this->assertNotFalse($path);
        file_put_contents($path, 'source');
        $db = new ScryfallBulkSourceTrackerDbStub();
        $tracker = new ScryfallBulkSourceTracker($db);

        $this->assertTrue($tracker->isCurrent('oracle_tags', 'https://example.test/source', $path));
        $tracker->markStarted('oracle_tags', 'https://example.test/source', $path);
        $tracker->markCompleted('oracle_tags', 'https://example.test/source', $path);

        $this->assertSame('oracle_tags', $db->parameters[0][0]);
        $this->assertSame('running', $db->parameters[1][6]);
        $this->assertSame(0, $db->parameters[1][7]);
        $this->assertSame('completed', $db->parameters[2][6]);
        $this->assertSame(1, $db->parameters[2][7]);
        $this->assertSame(hash_file('sha256', $path), $db->parameters[2][5]);
        unlink($path);
    }

    public function testMarkMethodsSkipGracefullyWhenLocalSourceIsMissing(): void
    {
        $missing = sys_get_temp_dir() . '/scryfall-source-missing-' . uniqid() . '.jsonl.gz';
        $db = new ScryfallBulkSourceTrackerDbStub();
        $tracker = new ScryfallBulkSourceTracker($db);

        // Must not throw when the import quarantined or removed the local file.
        $tracker->markStarted('default_cards', 'https://example.test/source', $missing);
        $tracker->markCompleted('default_cards', 'https://example.test/source', $missing);
        $tracker->markFailed('default_cards', 'https://example.test/source', $missing);

        $this->assertSame([], $db->parameters, 'No source state should be written for a missing file');
    }
}
