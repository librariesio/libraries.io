# frozen_string_literal: true

require "rails_helper"

describe "SearchController" do
  let!(:project) { create(:project) }
  let(:search_criteria) { project.name }
  let(:user) { create :user }

  describe "GET /search", type: :request do
    it "requires a log in to search" do
      visit search_path(params: { q: search_criteria })
      expect(page).to have_content "Login to Libraries.io"
    end

    context "when logged in" do
      before do
        login(user)
      end

      context "without search criteria" do
        let(:search_criteria) { "" }

        it "renders instructions to try again" do
          visit search_path(params: { q: search_criteria })

          expect(page).not_to have_content project.name
          expect(page).to have_content "Please provide search criteria and try again"
        end
      end

      it "renders results" do
        visit search_path(params: { q: search_criteria })
        expect(page).to have_content project.name
      end

      it "renders results when only filters are given" do
        visit search_path(params: { platforms: project.platform, sort: "rank", order: "desc" })
        expect(page).to have_content project.name
      end

      context "with more results than fit on one page" do
        let(:sql_queries) { [] }

        before do
          allow(Project).to receive(:per_page).and_return(2)
          create(:project, name: project.name, platform: "NPM")
          create(:project, name: project.name, platform: "Go")
        end

        def count_queries_for
          subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
            sql_queries << payload[:sql] if payload[:sql].match?(/\ASELECT COUNT/i)
          end
          yield
        ensure
          ActiveSupport::Notifications.unsubscribe(subscriber)
        end

        it "links to the next page without counting every match" do
          count_queries_for { visit search_path(params: { q: search_criteria }) }

          expect(page).to have_content "1 - 2 packages"
          expect(page).to have_link "Next"
          expect(sql_queries).to be_empty
        end

        it "renders the last page without a next link" do
          visit search_path(params: { q: search_criteria, page: 2 })

          expect(page).to have_content "3 - 3 packages"
          expect(page).to have_link "Previous"
          expect(page).not_to have_link "Next"
        end
      end

      it "does not render projects that don't match the filters" do
        visit search_path(params: { platforms: "Go" })
        expect(page).not_to have_content project.name
      end
    end
  end

  describe "GET /search.atom", type: :request do
    it "requires a log in to search" do
      visit search_path(params: { q: search_criteria }, format: :atom)
      expect(page).to have_content "Login to Libraries.io"
    end

    context "when logged in" do
      before do
        login(user)
      end

      context "without search criteria" do
        let(:search_criteria) { "" }

        it "renders no results" do
          visit search_path(params: { q: search_criteria }, format: :atom)

          expect(page).not_to have_content project.name
        end
      end

      it "renders an atom feed of results" do
        visit search_path(params: { q: search_criteria }, format: :atom)
        expect(page).to have_content project.name
      end
    end
  end
end
