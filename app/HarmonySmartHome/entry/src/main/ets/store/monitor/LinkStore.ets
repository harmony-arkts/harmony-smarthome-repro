import { LinkQuality } from '../../model/Models';
import { LINK_SCHEDULER, LinkScheduler, LinkState } from '../../util/LinkScheduler';
import { DISTRIBUTED_MANAGER, PeerDevice } from '../../util/DistributedManager';

import { LogStore } from '../system/LogStore';

@ObservedV2
export class LinkStore {
  @Trace links: LinkQuality[] = [];
  @Trace activeLink: string = '5GHz Wi-Fi';
  @Trace avgLatency: number = 4.5;
  @Trace switchCount: number = 0;
  @Trace peers: PeerDevice[] = [];

  private logStore: LogStore;

  constructor(logStore: LogStore) {
    this.logStore = logStore;
    this.initLinks();
  }

  private initLinks(): void {
    let states: LinkState[] = LINK_SCHEDULER.getLinkStates();
    let list: LinkQuality[] = [];
    for (let i: number = 0; i < states.length; i++) {
      let l: LinkQuality = new LinkQuality(states[i].name);
      l.active = states[i].name === this.activeLink;
      list.push(l);
    }
    this.links = list;
  }

  sync(scheduler: LinkScheduler): void {
    let states: LinkState[] = scheduler.getLinkStates();
    let list: LinkQuality[] = [];
    for (let i: number = 0; i < states.length; i++) {
      let s: LinkState = states[i];
      let l: LinkQuality = new LinkQuality(s.name);
      l.bandwidth = s.bandwidth;
      l.latency = s.latency;
      l.lossRate = s.lossRate;
      l.power = s.power;
      l.score = s.score;
      l.active = s.name === scheduler.getActiveLink();
      list.push(l);
      if (l.active) {
        this.avgLatency = Math.round(l.latency * 10) / 10;
      }
    }
    this.links = list;
    this.activeLink = scheduler.getActiveLink();
    this.switchCount = scheduler.getSwitchCount();
  }

  refreshPeers(): void {
    this.peers = DISTRIBUTED_MANAGER.getTrustedDevices();
    if (this.peers.length > 0) {
      this.logStore.add('success', `发现 ${this.peers.length} 台超级终端可信设备`, '分布式');
    }
  }
}
