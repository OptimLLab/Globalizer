/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//             LOBACHEVSKY STATE UNIVERSITY OF NIZHNY NOVGOROD             //
//                                                                         //
//                       Copyright (c) 2026 by UNN.                        //
//                          All Rights Reserved.                           //
//                                                                         //
//  File:      RandomForest.cpp                                            //
//                                                                         //
//  Назначение: Реализация класса случайного леса                         //
//                                                                         //
//  Author(s): Gerasimov A.                                                //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#include "RandomForest.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>
#include <utility>

namespace
{
  // На время обучения подставляем генератор леса, затем возвращаем генератор потока
  class ScopedRandomGenerator
  {
    cv::RNG& generator;
  public:
    explicit ScopedRandomGenerator(cv::RNG& value) : generator(value)
    {
      std::swap(cv::theRNG(), generator);
    }
    ~ScopedRandomGenerator()
    {
      std::swap(cv::theRNG(), generator);
    }
  };
}

RandomForest::RandomForest(int _treeCount, int _maxDepth, int _minSampleCount,
  double _regressionAccuracy, int _activeVarCount, unsigned int seed) :
  treeCount(_treeCount), maxDepth(_maxDepth), minSampleCount(_minSampleCount),
  regressionAccuracy(_regressionAccuracy), activeVarCount(_activeVarCount),
  dimension(0), generator(seed)
{
  if (treeCount <= 0)
    throw std::invalid_argument("RandomForestTreeCount must be positive");
  if (maxDepth <= 0)
    throw std::invalid_argument("RandomForestMaxDepth must be positive");
  if (minSampleCount <= 0)
    throw std::invalid_argument("RandomForestMinSampleCount must be positive");
  if (!std::isfinite(regressionAccuracy) || regressionAccuracy < 0 ||
    regressionAccuracy > std::numeric_limits<float>::max())
    throw std::invalid_argument("RandomForestRegressionAccuracy must be finite, nonnegative and fit in float");
}

void RandomForest::Clear()
{
  model.release();
  dimension = 0;
}

bool RandomForest::IsTrained() const
{
  return !model.empty() && model->isTrained();
}

void RandomForest::Train(const std::vector<std::vector<double>>& samples,
  const std::vector<double>& responses)
{
  Clear();
  if (samples.size() != responses.size())
    throw std::invalid_argument("RandomForest: sample and response counts differ");
  if (samples.empty())
    return;
  if (samples.front().empty() || samples.size() > std::numeric_limits<int>::max() ||
    samples.front().size() > std::numeric_limits<int>::max())
    throw std::invalid_argument("RandomForest: invalid training matrix dimensions");

  int count = static_cast<int>(samples.size());
  int featureCount = static_cast<int>(samples.front().size());
  cv::Mat inputs(count, featureCount, CV_32F);
  cv::Mat outputs(count, 1, CV_32F);
  for (int i = 0; i < count; i++)
  {
    if (samples[i].size() != static_cast<size_t>(featureCount))
      throw std::invalid_argument("RandomForest: sample dimensions differ");
    for (int j = 0; j < featureCount; j++)
    {
      if (!std::isfinite(samples[i][j]) || std::fabs(samples[i][j]) > std::numeric_limits<float>::max())
        throw std::invalid_argument("RandomForest: coordinate is outside the float range");
      inputs.at<float>(i, j) = static_cast<float>(samples[i][j]);
    }
    if (!std::isfinite(responses[i]) || std::fabs(responses[i]) > std::numeric_limits<float>::max())
      throw std::invalid_argument("RandomForest: response is outside the float range");
    outputs.at<float>(i, 0) = static_cast<float>(responses[i]);
  }

  cv::Ptr<cv::ml::RTrees> trainedModel = cv::ml::RTrees::create();
  trainedModel->setMaxDepth(maxDepth);
  trainedModel->setMinSampleCount(minSampleCount);
  trainedModel->setRegressionAccuracy(static_cast<float>(regressionAccuracy));
  trainedModel->setUseSurrogates(false);
  trainedModel->setCVFolds(0);
  trainedModel->setActiveVarCount(activeVarCount > 0 ? activeVarCount : std::max(1, featureCount / 2));
  trainedModel->setTermCriteria(cv::TermCriteria(cv::TermCriteria::MAX_ITER, treeCount, 0.1));

  ScopedRandomGenerator randomState(generator);
  if (!trainedModel->train(inputs, cv::ml::ROW_SAMPLE, outputs))
    throw std::runtime_error("RandomForest: OpenCV training failed");
  model = trainedModel;
  dimension = featureCount;
}

double RandomForest::Predict(const double* x) const
{
  if (!IsTrained())
    return 0.0;

  cv::Mat sample(1, dimension, CV_32F);
  for (int j = 0; j < dimension; j++)
  {
    if (!std::isfinite(x[j]) || std::fabs(x[j]) > std::numeric_limits<float>::max())
      throw std::invalid_argument("RandomForest: coordinate is outside the float range");
    sample.at<float>(0, j) = static_cast<float>(x[j]);
  }
  return model->predict(sample);
}
