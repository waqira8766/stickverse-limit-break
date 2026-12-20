/**
 * Unit tests for camera framing, clamping, and deterministic behavior.
 */

import { describe, it, expect, vi, beforeEach } from 'vitest';
import { FightCamera } from '../../src/camera/FightCamera';
import { CAMERA } from '../../src/core/constants';
import type { EventBus } from '../../src/core/Events';

// Mock EventBus
class MockEventBus {
  private handlers = new Map<string, Set<(payload: unknown) => void>>();

  on(key: string, handler: (payload: unknown) => void): () => void {
    let set = this.handlers.get(key);
    if (!set) {
      set = new Set();
      this.handlers.set(key, set);
    }
    set.add(handler);
    return () => set?.delete(handler);
  }

  emit(key: string, payload: unknown): void {
    const set = this.handlers.get(key);
    if (!set) return;
    for (const handler of set) {
      try {
        handler(payload);
      } catch (error) {
        console.error(`[MockEventBus] ${key} handler failed`, error);
      }
    }
  }

  clear(): void {
    this.handlers.clear();
  }
}

// Mock Battle for testing
class MockBattle {
  fighters: Array<{
    x: number;
    y: number;
    z: number;
    transformed: boolean;
    facing: number;
  }> = [];
  phase: 'intro' | 'fight' | 'roundEnd' | 'matchEnd' = 'fight';
  phaseTicks = 0;
  tick = 0;
  winner: 0 | 1 | null = null;
  cinematic = null;

  constructor() {
    this.fighters = [
      { x: -4.4, y: 0, z: 0, transformed: false, facing: 1 },
      { x: 4.4, y: 0, z: 0, transformed: false, facing: -1 },
    ];
  }

  setFighterPositions(x1: number, y1: number, x2: number, y2: number): void {
    this.fighters[0].x = x1;
    this.fighters[0].y = y1;
    this.fighters[1].x = x2;
    this.fighters[1].y = y2;
  }

  setPhase(phase: typeof this.phase): void {
    this.phase = phase;
  }

  setWinner(winner: 0 | 1 | null): void {
    this.winner = winner;
  }
}

describe('FightCamera', () => {
  let eventBus: MockEventBus;
  let camera: FightCamera;
  let mockBattle: MockBattle;

  beforeEach(() => {
    eventBus = new MockEventBus();
    camera = new FightCamera(eventBus as unknown as EventBus);
    mockBattle = new MockBattle();
    camera.setSize(1920, 1080);
  });

  describe('Initialization', () => {
    it('should initialize with correct default values', () => {
      expect(camera.mode).toBe('menu');
      expect(camera.camera.fov).toBe(CAMERA.fov);
      expect(camera.position.x).toBe(0);
      expect(camera.position.y).toBe(3.2);
      expect(camera.position.z).toBe(11);
      expect(camera.lookAt.x).toBe(0);
      expect(camera.lookAt.y).toBe(1.1);
      expect(camera.lookAt.z).toBe(0);
    });

    it('should have correct aspect ratio after setSize', () => {
      camera.setSize(1920, 1080);
      expect(camera.camera.aspect).toBe(1920 / 1080);
    });
  });

  describe('setReduceMotion', () => {
    it('should set reduceMotion flag', () => {
      expect(camera['reduceMotion']).toBe(false);
      camera.setReduceMotion(true);
      expect(camera['reduceMotion']).toBe(true);
    });
  });

  describe('kick', () => {
    it('should increase trauma within bounds', () => {
      camera.kick(0.5, 10);
      expect(camera.trauma).toBeGreaterThan(0);
      expect(camera.trauma).toBeLessThanOrEqual(1.2);
    });

    it('should cap trauma at maximum', () => {
      camera.kick(2.0, 100);
      expect(camera.trauma).toBe(1.2);
    });
  });

  describe('showcase', () => {
    it('should set mode to showcase', () => {
      const position = new Vector3(0, 0, 0);
      camera.showcase(position, 1);
      expect(camera.mode).toBe('showcase');
    });
  });

  describe('setMode', () => {
    it('should change camera mode', () => {
      camera.setMode('fight');
      expect(camera.mode).toBe('fight');
      camera.setMode('cinematic');
      expect(camera.mode).toBe('cinematic');
    });
  });

  describe('update - Fight Mode', () => {
    beforeEach(() => {
      camera.setMode('fight');
      mockBattle.setPhase('fight');
    });

    it('should update camera position based on fighter positions', () => {
      mockBattle.setFighterPositions(-5, 0, 5, 0);
      camera.update(1/60, mockBattle as any);
      
      // Camera should be between fighters
      expect(camera.position.x).toBeGreaterThan(-1);
      expect(camera.position.x).toBeLessThan(1);
      expect(camera.position.z).toBeGreaterThan(7);
      expect(camera.position.z).toBeLessThan(13);
    });

    it('should handle tall forms with increased height', () => {
      mockBattle.fighters[0].transformed = true;
      mockBattle.fighters[0].y = 2.0;
      mockBattle.setFighterPositions(-5, 2.0, 5, 0);
      
      camera.update(1/60, mockBattle as any);
      
      // Camera should be higher for tall forms
      expect(camera.desired.y).toBeGreaterThan(CAMERA.height);
    });

    it('should detect teleports and snap camera', () => {
      // Initial positions
      mockBattle.setFighterPositions(-5, 0, 5, 0);
      camera.update(1/60, mockBattle as any);
      
      // Teleport fighter 0 (large movement)
      mockBattle.setFighterPositions(10, 0, 5, 0);
      camera.update(1/60, mockBattle as any);
      
      // After teleport detection, camera should snap closer to desired
      // Note: teleport detection happens on the second frame
      // So we need to update again for the snap to take effect
      camera.update(1/60, mockBattle as any);
      
      // Camera should have snapped (position should be close to desired)
      expect(camera.position.x).toBeCloseTo(camera.desired.x, 0.5);
    });

    it('should handle narrow aspect ratios', () => {
      camera.setSize(390, 844); // Narrow mobile aspect
      mockBattle.setFighterPositions(-5, 0, 5, 0);
      
      camera.update(1/60, mockBattle as any);
      
      // Camera should pull back for narrow aspect
      expect(camera.desired.z).toBeGreaterThan(CAMERA.minDistance);
    });

    it('should focus on winner in result mode', () => {
      mockBattle.setPhase('matchEnd');
      mockBattle.setWinner(0);
      mockBattle.setFighterPositions(-3, 0, 7, 0);
      
      camera.update(1/60, mockBattle as any);
      
      // Camera should focus more on winner (fighter 0 at x=-3)
      expect(camera.mode).toBe('result');
    });
  });

  describe('update - Menu Mode', () => {
    beforeEach(() => {
      camera.setMode('menu');
    });

    it('should animate menu camera', () => {
      const initialX = camera.position.x;
      const initialY = camera.position.y;
      const initialZ = camera.position.z;
      
      camera.update(1/60, null);
      
      // Position should change (animating)
      expect(camera.position.x).not.toBe(initialX);
      expect(camera.position.y).not.toBe(initialY);
    });

    it('should target correct FOV', () => {
      // FOV interpolation is exponential, need multiple frames
      for (let i = 0; i < 20; i++) {
        camera.update(1/60, null);
      }
      // Starting from 38, after 20 frames should be close to 40
      expect(camera.camera.fov).toBeGreaterThan(39);
      expect(camera.camera.fov).toBeLessThan(40.5);
    });
  });

  describe('update - Showcase Mode', () => {
    beforeEach(() => {
      const position = new Vector3(0, 0, 0);
      camera.showcase(position, 1);
    });

    it('should orbit around showcase position', () => {
      const initialX = camera.position.x;
      camera.update(1/60, null);
      
      // Position should change as it orbits
      expect(camera.position.x).not.toBe(initialX);
    });

    it('should target correct FOV', () => {
      // FOV interpolation is exponential, need multiple frames
      for (let i = 0; i < 20; i++) {
        camera.update(1/60, null);
      }
      // Starting from 38, moving to 33, after 20 frames should be moving towards 33
      expect(camera.camera.fov).toBeGreaterThan(34);
      expect(camera.camera.fov).toBeLessThan(38);
    });
  });

  describe('update - Cinematic Mode', () => {
    it('should use cinematic camera keys', () => {
      const mockCinematic = {
        cameraKey: {
          x: 5,
          y: 3,
          z: 8,
          lookX: 2,
          lookY: 1.5,
          lookZ: 0,
          fov: 25,
          cut: true,
          shake: 0.5,
        },
      };
      
      mockBattle.cinematic = mockCinematic as any;
      mockBattle.setPhase('fight');
      camera.setMode('fight');
      
      camera.update(1/60, mockBattle as any);
      
      expect(camera.mode).toBe('cinematic');
      // With cut=true, should snap to position
      expect(camera.position.x).toBeCloseTo(5, 0.01);
      expect(camera.position.y).toBeCloseTo(3, 0.01);
      expect(camera.position.z).toBeCloseTo(8, 0.01);
    });
  });

  describe('isCinematic', () => {
    it('should return true when in cinematic mode', () => {
      camera.setMode('cinematic');
      expect(camera.isCinematic).toBe(true);
    });

    it('should return false when not in cinematic mode', () => {
      camera.setMode('fight');
      expect(camera.isCinematic).toBe(false);
    });
  });

  describe('reset', () => {
    it('should reset camera to initial state', () => {
      // Modify camera state
      camera.position.set(10, 10, 10);
      camera.lookAt.set(5, 5, 5);
      camera.trauma = 1.0;
      camera.camera.fov = 100;
      
      camera.reset();
      
      expect(camera.position.x).toBe(0);
      expect(camera.position.y).toBe(3.2);
      expect(camera.position.z).toBe(11);
      expect(camera.lookAt.x).toBe(0);
      expect(camera.lookAt.y).toBe(1.1);
      expect(camera.lookAt.z).toBe(0);
      expect(camera.trauma).toBe(0);
      expect(camera.camera.fov).toBe(CAMERA.fov);
    });
  });

  describe('dispose', () => {
    it('should clear event handlers', () => {
      const disposeSpy = vi.spyOn(camera['disposal'], 'forEach');
      camera.dispose();
      expect(disposeSpy).toHaveBeenCalled();
      expect(camera['disposal']).toEqual([]);
    });
  });

  describe('Event Handling', () => {
    it('should respond to shake events', () => {
      const initialTrauma = camera.trauma;
      eventBus.emit('shake', { strength: 0.5, ticks: 10 });
      expect(camera.trauma).toBeGreaterThan(initialTrauma);
    });

    it('should respond to hit events', () => {
      const initialTrauma = camera.trauma;
      const initialImpactZoom = camera.impactZoom;
      
      eventBus.emit('hit', {
        damage: 100,
        critical: true,
        attackerId: 'test',
        defenderId: 'test2',
        point: { x: 0, y: 0, z: 0 },
        guard: false,
        parry: false,
        combo: 1,
        impact: 'heavy',
        attackerSide: 'left' as const,
        facing: 1 as const,
      });
      
      expect(camera.trauma).toBeGreaterThan(initialTrauma);
      expect(camera.impactZoom).toBeGreaterThan(initialImpactZoom);
    });

    it('should respond to parry events', () => {
      const initialTrauma = camera.trauma;
      const initialImpactZoom = camera.impactZoom;
      
      eventBus.emit('parry', {
        damage: 0,
        critical: true,
        attackerId: 'test',
        defenderId: 'test2',
        point: { x: 0, y: 0, z: 0 },
        guard: false,
        parry: true,
        combo: 1,
        impact: 'parry',
        attackerSide: 'left' as const,
        facing: 1 as const,
      });
      
      expect(camera.trauma).toBeGreaterThan(initialTrauma);
      expect(camera.impactZoom).toBeGreaterThan(initialImpactZoom);
    });
  });

  describe('Deterministic Behavior', () => {
    it('should produce consistent results with same inputs', () => {
      const eventBus1 = new MockEventBus();
      const camera1 = new FightCamera(eventBus1 as unknown as EventBus);
      camera1.setSize(1920, 1080);
      camera1.setMode('fight');
      
      const eventBus2 = new MockEventBus();
      const camera2 = new FightCamera(eventBus2 as unknown as EventBus);
      camera2.setSize(1920, 1080);
      camera2.setMode('fight');
      
      const battle1 = new MockBattle();
      const battle2 = new MockBattle();
      
      // Update both cameras with same inputs
      for (let i = 0; i < 10; i++) {
        camera1.update(1/60, battle1 as any);
        camera2.update(1/60, battle2 as any);
      }
      
      // Results should be identical
      expect(camera1.position.x).toBeCloseTo(camera2.position.x, 0.001);
      expect(camera1.position.y).toBeCloseTo(camera2.position.y, 0.001);
      expect(camera1.position.z).toBeCloseTo(camera2.position.z, 0.001);
    });
  });

  describe('Safe Framing Bounds', () => {
    it('should clamp camera position within safe bounds', () => {
      // Create extreme fighter positions
      mockBattle.setFighterPositions(-100, 0, 100, 0);
      mockBattle.setPhase('fight');
      camera.setMode('fight');
      
      camera.update(1/60, mockBattle as any);
      
      // Camera should be clamped to safe bounds
      expect(camera.position.x).toBeGreaterThanOrEqual(-10);
      expect(camera.position.x).toBeLessThanOrEqual(10);
      expect(camera.position.y).toBeGreaterThanOrEqual(0.5);
      expect(camera.position.y).toBeLessThanOrEqual(8);
      expect(camera.position.z).toBeGreaterThanOrEqual(5);
      expect(camera.position.z).toBeLessThanOrEqual(20);
    });
  });
});

// Import Vector3 for type checking
import { Vector3 } from 'three';
