# frozen_string_literal: true
# 우아보호수 읍면동 · 읍면동×수종 · 전국/시도 수종 페이지 (hub_site.rb 다음에 실행)
require 'json'
require_relative 'hub_site'

module WooaDongSite
  class Generator < Jekyll::Generator
    safe true
    priority :lowest

    MIN = 3
    MIN_SPECIES = 10

    def generate(site)
      file = File.join(site.source, '_rawdata/tree.json')
      return unless File.exist?(file)

      @site = site
      @hub = WooaHubSite::Generator.new(site.config)
      raw = JSON.parse(File.read(file, encoding: 'utf-8')).reject { |r| r['slug'].to_s.empty? }
      items = WooaHubSite.dedupe(raw).map do |t|
        t = t.merge('height' => WooaHubSite.height_m(t['height']), 'girth' => WooaHubSite.girth_m(t['girth']))
        sp = WooaHubSite.species(t['species'])
        extra = []
        extra << "수령 약 #{t['age']}년" if t['age'].to_i.positive?
        extra << "높이 #{WooaHubSite.num(t['height'])}m" if t['height']
        extra << "둘레 #{WooaHubSite.num(t['girth'])}m" if t['girth']
        { name: t['treeName'], url: "/tree/#{t['slug']}/", sido: t['doShort'], city: t['sigungu'].to_s,
          dong: dong_of(t['addr']), cat: sp, addr: t['addr'], phone: nil, extra: extra.join(' · '), raw: t }
      end
      n = dong_pages(items)
      m = species_pages(items)
      Jekyll.logger.info 'DongGenerator:', "읍면동 #{n}개 · 수종 #{m}개"
    end

    private

    def dong_of(addr)
      a = addr.to_s
      found = a.split[1, 5].to_a.map { |x| x.delete(',') }.find { |x| x =~ /\A[가-힣]{1,6}[0-9]*(읍|면|동)\z/ && x.length >= 2 && x !~ /(아파트|빌딩|타운)/ }
      return found if found

      m = a.match(/\(([가-힣]+[0-9]*동)(?=[,)\s])/)
      m && m[1]
    end

    def h(s)
      WooaHub.h(s)
    end

    def city_url(sido, city)
      "/region/#{sido}/#{WooaHub.slugify(city)}/"
    end

    def dong_url(sido, city, dong)
      "/dong/#{sido}/#{WooaHub.slugify(city)}/#{WooaHub.slugify(dong)}/"
    end

    def species_url(sp, sido = nil)
      sido ? "/species/#{WooaHub.slugify(sp)}/#{sido}/" : "/species/#{WooaHub.slugify(sp)}/"
    end

    def grid(list)
      "<div class=\"hub-grid\">#{list.map { |i| WooaHub.card(i, with_city: true) }.join}</div>"
    end

    def section(title, inner)
      "<div class=\"hub-section\"><h2>#{h(title)}</h2>#{inner}</div>"
    end

    def crumb(*parts)
      s = +'<nav class="breadcrumb"><a href="/">홈</a>'
      parts.each { |label, url| s << '<span>›</span>' << (url ? %(<a href="#{h(url)}">#{h(label)}</a>) : "<span>#{h(label)}</span>") }
      s << '</nav>'
    end

    def head(title, sub, lead)
      %(<div class="hub-header"><h1>#{h(title)}</h1><p>#{h(sub)}</p></div><p class="hub-lead">#{h(lead)}</p>) + WooaHub::AD
    end

    def note
      '<p class="hub-note">전국보호수표준데이터 기준입니다. 읍면동은 주소 표기로 나눴습니다. 수령·높이·둘레는 지정 당시 또는 조사 시점 값일 수 있고, 사유지에 있는 나무는 출입에 주의하세요.</p>'
    end

    def add(url, title, desc, body)
      @site.pages << WooaHub::Page.new(@site, url[1..-2], title, desc[0, 155], body + note)
    end

    def oldest(list)
      list.select { |i| i[:raw]['age'].to_i.positive? }.max_by { |i| i[:raw]['age'].to_i }
    end

    def old_line(list)
      t = oldest(list)
      t ? " 가장 오래된 나무는 #{t[:name]}(#{t[:cat]}, 약 #{t[:raw]['age']}년)입니다." : ''
    end

    def dong_pages(items)
      count = 0
      usable = items.select { |i| i[:dong] && i[:sido] != '세종' && WooaHub.valid_city?(i[:city]) }
      usable.group_by { |i| [i[:sido], i[:city]] }.each do |(sido, city), list|
        dongs = list.group_by { |i| i[:dong] }.select { |_, v| v.size >= MIN }
        next if dongs.empty?

        dongs.each do |dong, sub|
          cats = WooaHub.tally(sub.map { |i| i[:cat] })
          lead = "#{sido} #{city} #{dong}의 보호수는 #{sub.size}건입니다. #{cats.first(4).map { |c, n| "#{c} #{n}건" }.join(', ')}입니다.#{old_line(sub)}"
          body = crumb([sido, "/region/#{sido}/"], [city, city_url(sido, city)], [dong, nil])
          body << head("#{dong} 보호수", "#{sido} #{city} · 총 #{sub.size}건", lead)
          body << @hub.send(:stats, sub)
          body << section("#{dong} 보호수 목록", grid(sub.sort_by { |i| -i[:raw]['age'].to_i }))
          others = dongs.reject { |d, _| d == dong }.sort_by { |d, v| [-v.size, d] }.map { |d, v| [d, v.size, dong_url(sido, city, d)] }
          body << section("#{city} 다른 읍면동", WooaHub.chips(others)) unless others.empty?
          sps = cats.filter_map { |c, n| [c, n, species_url(c)] if items.count { |i| i[:cat] == c } >= MIN_SPECIES && c != '기타' }
          body << section('수종별 보호수', WooaHub.chips(sps)) unless sps.empty?
          add(dong_url(sido, city, dong), "#{city} #{dong} 보호수 #{sub.size}건 - 수령·수종 (#{sido})",
              "#{sido} #{city} #{dong} 보호수 #{sub.size}건의 수종·수령·위치.#{old_line(sub)}", body)
          count += 1
        end
        page = @site.pages.find { |p| p.url == city_url(sido, city) }
        next unless page

        chips = WooaHub.chips(dongs.sort_by { |d, v| [-v.size, d] }.map { |d, v| [d, v.size, dong_url(sido, city, d)] })
        page.content = "#{page.content}<div class=\"hub-section\"><h2>#{h(city)} 읍면동별 보호수</h2>#{chips}</div>"
      end
      count
    end

    def species_pages(items)
      count = 0
      groups = items.group_by { |i| i[:cat] }.select { |c, v| c != '기타' && v.size >= MIN_SPECIES }
      order = groups.sort_by { |c, v| [-v.size, c] }
      order.each do |sp, list|
        by_sido = list.group_by { |i| i[:sido] }.select { |_, v| v.size >= MIN }
        old = list.sort_by { |i| -i[:raw]['age'].to_i }
        lead = "전국에 보호수로 지정된 #{WooaHub.josa(sp, '은', '는')} #{list.size}건입니다. 많은 지역은 #{by_sido.sort_by { |_, v| -v.size }.first(3).map { |s, v| "#{s} #{v.size}건" }.join(', ')}입니다.#{old_line(list)}"
        body = crumb(['수종별 보호수', '/species/'], [sp, nil]) + head("#{sp} 보호수", "전국 #{list.size}건", lead)
        body << section('시도별', WooaHub.chips(by_sido.sort_by { |_, v| -v.size }.map { |s, v| [s, v.size, species_url(sp, s)] }))
        body << @hub.send(:stats, list)
        body << section("수령이 많은 #{sp} 30그루", grid(old.first(30)))
        add(species_url(sp), "#{sp} 보호수 #{list.size}건 - 전국 위치와 수령", "전국 #{sp} 보호수 #{list.size}건.#{old_line(list)}", body)
        count += 1

        by_sido.each do |sido, sub|
          lead2 = "#{sido}에 보호수로 지정된 #{WooaHub.josa(sp, '은', '는')} #{sub.size}건입니다.#{old_line(sub)}"
          b = crumb(['수종별 보호수', '/species/'], [sp, species_url(sp)], [sido, nil]) + head("#{sido} #{sp} 보호수", "총 #{sub.size}건", lead2)
          b << @hub.send(:stats, sub)
          b << section("#{sido} #{sp} 보호수 (수령 순)", grid(sub.sort_by { |i| -i[:raw]['age'].to_i }.first(120)))
          b << section("다른 지역 #{sp}", WooaHub.chips(by_sido.reject { |s, _| s == sido }.map { |s, v| [s, v.size, species_url(sp, s)] }))
          add(species_url(sp, sido), "#{sido} #{sp} 보호수 #{sub.size}건", lead2, b)
          count += 1
        end
      end
      lead = "보호수로 #{MIN_SPECIES}건 이상 지정된 수종 #{order.size}가지입니다."
      body = crumb(['수종별 보호수', nil]) + head('수종별 보호수', "#{order.size}개 수종", lead)
      body << WooaHub.chips(order.map { |c, v| [c, v.size, species_url(c)] })
      add('/species/', '수종별 보호수 - 느티나무·은행나무·팽나무', lead, body)
      count + 1
    end
  end
end
